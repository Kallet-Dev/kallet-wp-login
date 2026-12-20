<?php
/**
 * Plugin Name: Kallet WP Login
 * Description: Tar emot signerade engångslänkar från menyradsappen Kallet WP Login och loggar in en användare i wp-admin.
 * Version: 0.14.0
 * Requires PHP: 7.4
 * License: GPL-2.0-or-later
 *
 * Uppdaterar sig själv från GitHub-releaser (Kallet-Dev/kallet-wp-login). Stäng av med
 * define( 'KALLET_LOGIN_NO_AUTOUPDATE', true ); i wp-config.php.
 *
 * Fungerar både som vanligt tillägg och som mu-plugin (lägg filen i wp-content/mu-plugins/).
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

if ( ! class_exists( 'Kallet_WP_Login' ) ) :

final class Kallet_WP_Login {

	const OPTION_SECRET = 'kallet_wp_login_secret';
	const CLAUDE_OPTION = 'kallet_wp_login_claude';
	const CLAUDE_LOG    = 'kallet_wp_login_claude_log';
	const CLAUDE_LOGIN  = 'claude-assistant';
	const VERSION       = '0.14.0';
	const MAX_AGE       = 60;  // Sekunder en länk gäller.
	const MAX_FUTURE    = 10;  // Tillåten klockavvikelse framåt.
	const MAX_FAILURES  = 10;  // Misslyckade försök per IP och fönster.
	const FAIL_WINDOW   = 300; // Sekunder.

	public static function init() {
		add_action( 'init', array( __CLASS__, 'maybe_login' ), 1 );
		add_action( 'admin_menu', array( __CLASS__, 'admin_menu' ) );
		// add_action är samma sak som add_filter i WordPress. Används för filtren så att testerna kan stubba en funktion.
		add_action( 'wp_authenticate_application_password_errors', array( __CLASS__, 'claude_gate' ), 10, 4 );
		add_action( 'rest_pre_dispatch', array( __CLASS__, 'claude_log' ), 10, 3 );
		add_action( 'rest_api_init', array( __CLASS__, 'elementor_routes' ) );
	}

	/** Hemlig nyckel: konstanten i wp-config.php vinner, annars sparas en slumpad i databasen. */
	public static function secret() {
		if ( defined( 'KALLET_LOGIN_SECRET' ) && is_string( KALLET_LOGIN_SECRET ) && strlen( KALLET_LOGIN_SECRET ) >= 32 ) {
			return KALLET_LOGIN_SECRET;
		}
		$secret = get_option( self::OPTION_SECRET );
		if ( ! is_string( $secret ) || strlen( $secret ) < 32 ) {
			$secret = bin2hex( random_bytes( 32 ) );
			update_option( self::OPTION_SECRET, $secret, false );
		}
		return $secret;
	}

	public static function sign( $secret, $user, $ts, $nonce ) {
		return hash_hmac( 'sha256', $user . "\n" . $ts . "\n" . $nonce, $secret );
	}

	/**
	 * Kontrollerar en länk. Returnerar användaren eller en felkod (sträng).
	 *
	 * @param array $q   Frågeparametrar (u, t, n, s).
	 * @param int   $now Aktuell tid, injicerbar för tester.
	 */
	public static function verify( array $q, $secret, $now ) {
		foreach ( array( 'u', 't', 'n', 's' ) as $k ) {
			if ( ! isset( $q[ $k ] ) || ! is_string( $q[ $k ] ) || '' === $q[ $k ] || strlen( $q[ $k ] ) > 200 ) {
				return 'malformed';
			}
		}
		if ( ! ctype_digit( $q['t'] ) || ! preg_match( '/^[A-Za-z0-9_-]{6,64}$/', $q['n'] ) ) {
			return 'malformed';
		}
		$expected = self::sign( $secret, $q['u'], $q['t'], $q['n'] );
		if ( ! hash_equals( $expected, strtolower( $q['s'] ) ) ) {
			return 'bad_signature';
		}
		$age = $now - (int) $q['t'];
		if ( $age > self::MAX_AGE || $age < -self::MAX_FUTURE ) {
			return 'expired';
		}
		return 'ok';
	}

	/** Installerade teman (slug => version) och aktivt tema. Visas bara för en korrekt signerad kontroll. */
	private static function themes_info() {
		if ( ! function_exists( 'wp_get_themes' ) ) {
			return array();
		}
		$out = array();
		foreach ( wp_get_themes() as $slug => $theme ) {
			$out[ (string) $slug ] = (string) $theme->get( 'Version' );
			if ( count( $out ) >= 60 ) {
				break;
			}
		}
		return array(
			'themes'      => (object) $out,
			'activeTheme' => function_exists( 'get_stylesheet' ) ? (string) get_stylesheet() : '',
		);
	}

	/** Signatur för en temauppladdning. Binder zip-filens hash till engångsvärdet. */
	public static function sign_theme( $secret, $hash, $nonce ) {
		return hash_hmac( 'sha256', "theme\n" . $hash . "\n" . $nonce, $secret );
	}

	/**
	 * Granskar en tema-zip. Returnerar array( slug, version ) eller en felkod (sträng).
	 *
	 * @param string $path    Sökväg till zip-filen.
	 * @param array  $allowed Tillåtna temanamn (slug).
	 */
	public static function inspect_theme_zip( $path, array $allowed ) {
		if ( ! class_exists( 'ZipArchive' ) ) {
			return 'no_ziparchive';
		}
		$zip = new ZipArchive();
		if ( true !== $zip->open( $path ) ) {
			return 'bad_zip';
		}
		$slug = null;
		for ( $i = 0; $i < $zip->numFiles; $i++ ) {
			$name  = (string) $zip->getNameIndex( $i );
			$parts = explode( '/', $name );
			if ( '' === $name || '/' === $name[0] || false !== strpos( $name, '\\' ) || in_array( '..', $parts, true ) ) {
				$zip->close();
				return 'bad_zip';
			}
			if ( 0 === strpos( $name, '__MACOSX/' ) ) { // WordPress hoppar över dessa vid uppackning.
				continue;
			}
			if ( null === $slug ) {
				$slug = $parts[0];
			} elseif ( $slug !== $parts[0] ) {
				$zip->close();
				return 'bad_zip';
			}
		}
		if ( ! is_string( $slug ) || ! preg_match( '/^[a-z0-9_-]{1,64}$/', $slug ) ) {
			$zip->close();
			return 'bad_zip';
		}
		if ( ! in_array( $slug, $allowed, true ) ) {
			$zip->close();
			return 'slug_not_allowed';
		}
		$css = $zip->getFromName( $slug . '/style.css' );
		$zip->close();
		if ( ! is_string( $css ) || ! preg_match( '/^[ \t\/*#@]*Version:\s*(.+)$/mi', substr( $css, 0, 8192 ), $m ) ) {
			return 'bad_zip';
		}
		return array( $slug, trim( $m[1] ) );
	}

	// ---- Åtkomst för Claude: en egen användare med programlösenord som kan slås på och av härifrån. ----

	/** Sparat tillstånd: användar-id och när åtkomsten går ut (0 = avstängd). */
	private static function claude_state() {
		$o   = get_option( self::CLAUDE_OPTION, array() );
		$o   = is_array( $o ) ? $o : array();
		$uid = isset( $o['uid'] ) ? (int) $o['uid'] : 0;
		return array(
			'uid'   => $uid,
			'until' => isset( $o['until'] ) ? (int) $o['until'] : 0,
			'role'  => isset( $o['role'] ) ? (string) $o['role'] : '',
			'ok'    => $uid > 0 && false !== get_userdata( $uid ),
		);
	}

	/** När programlösenordet senast användes (0 = aldrig). Visar att någon har lagt in det och provat det. */
	private static function claude_last_used( $uid ) {
		$last = 0;
		if ( $uid > 0 && class_exists( 'WP_Application_Passwords' ) ) {
			foreach ( (array) WP_Application_Passwords::get_user_application_passwords( $uid ) as $item ) {
				if ( is_array( $item ) && ! empty( $item['last_used'] ) ) {
					$last = max( $last, (int) $item['last_used'] );
				}
			}
		}
		return $last;
	}

	private static function claude_summary() {
		$s = self::claude_state();
		return (object) array(
			'lastUsed' => $s['ok'] ? self::claude_last_used( $s['uid'] ) : 0,
			'exists'  => $s['ok'],
			'enabled' => $s['ok'] && $s['until'] > time(),
			'until'   => $s['ok'] ? $s['until'] : 0,
			'role'    => $s['ok'] ? $s['role'] : '',
		);
	}

	/** Stänger av inloggning med Claudes programlösenord när åtkomsten är av eller har gått ut. */
	public static function claude_gate( $error, $user, $item = null, $password = null ) {
		$s = self::claude_state();
		if ( $s['ok'] && is_object( $user ) && isset( $user->ID ) && (int) $user->ID === $s['uid'] && $s['until'] <= time() ) {
			if ( ! is_object( $error ) || ! method_exists( $error, 'add' ) ) {
				$error = new WP_Error();
			}
			$error->add( 'kallet_claude_off', 'Åtkomsten är avstängd.' );
		}
		return $error;
	}

	/** Loggar vad Claudes användare gör via REST (de senaste 100 anropen). */
	public static function claude_log( $result, $server = null, $request = null ) {
		$s = self::claude_state();
		if ( $s['ok'] && $request && get_current_user_id() === $s['uid'] ) {
			$log   = get_option( self::CLAUDE_LOG, array() );
			$log   = is_array( $log ) ? $log : array();
			$log[] = array( 't' => time(), 'm' => (string) $request->get_method(), 'r' => substr( (string) $request->get_route(), 0, 200 ) );
			update_option( self::CLAUDE_LOG, array_slice( $log, -100 ), false );
		}
		return $result;
	}

	// ---- Elementor: Claude kan läsa och skriva en sidas Elementor-innehåll medan åtkomsten är på. ----

	const EL_MAX_BYTES = 5242880; // 5 MB.
	const EL_KEEP      = 8;       // Antal säkerhetskopior per sida.

	public static function elementor_routes() {
		if ( ! function_exists( 'register_rest_route' ) ) {
			return;
		}
		$perm = array( __CLASS__, 'elementor_permission' );
		register_rest_route( 'kallet/v1', '/elementor/(?P<id>\d+)', array(
			array( 'methods' => 'GET', 'callback' => array( __CLASS__, 'elementor_get' ), 'permission_callback' => $perm ),
			array( 'methods' => 'POST', 'callback' => array( __CLASS__, 'elementor_save' ), 'permission_callback' => $perm ),
		) );
		register_rest_route( 'kallet/v1', '/elementor/(?P<id>\d+)/restore', array(
			array( 'methods' => 'POST', 'callback' => array( __CLASS__, 'elementor_restore' ), 'permission_callback' => $perm ),
		) );
	}

	/** Bara Claudes användare, och bara medan åtkomsten är påslagen. */
	public static function elementor_permission( $request = null ) {
		$s = self::claude_state();
		if ( ! $s['ok'] || get_current_user_id() !== $s['uid'] || $s['until'] <= time() ) {
			return false;
		}
		$id = $request ? (int) $request->get_param( 'id' ) : 0;
		return $id > 0 && current_user_can( 'edit_post', $id );
	}

	private static function elementor_hash( $raw ) {
		return sha1( (string) $raw );
	}

	private static function elementor_raw( $id ) {
		$raw = get_post_meta( $id, '_elementor_data', true );
		return is_string( $raw ) ? $raw : '';
	}

	/** Alla element ska ha elType och id; ingen annan struktur släpps in. */
	public static function elementor_valid( $data, $depth = 0 ) {
		if ( ! is_array( $data ) || $depth > 40 ) {
			return false;
		}
		foreach ( $data as $el ) {
			if ( ! is_array( $el ) || empty( $el['elType'] ) || ! is_string( $el['elType'] ) || ! isset( $el['id'] ) || ! is_scalar( $el['id'] ) ) {
				return false;
			}
			if ( isset( $el['elements'] ) && ! self::elementor_valid( $el['elements'], $depth + 1 ) ) {
				return false;
			}
		}
		return true;
	}

	private static function elementor_backups( $id ) {
		$out = array();
		foreach ( (array) get_post_meta( $id, '_kallet_el_backup' ) as $b ) {
			$b = is_string( $b ) ? json_decode( $b, true ) : null;
			if ( is_array( $b ) && isset( $b['t'], $b['d'] ) ) {
				$out[] = $b;
			}
		}
		return $out;
	}

	private static function elementor_clear_cache( $id ) {
		delete_post_meta( $id, '_elementor_css' );
		if ( class_exists( '\\Elementor\\Plugin' ) && isset( \Elementor\Plugin::$instance->files_manager ) ) {
			\Elementor\Plugin::$instance->files_manager->clear_cache();
		}
		clean_post_cache( $id );
	}

	private static function elementor_write( $id, $json ) {
		update_post_meta( $id, '_elementor_data', wp_slash( $json ) );
		update_post_meta( $id, '_elementor_edit_mode', 'builder' );
		self::elementor_clear_cache( $id );
	}

	/** Sparar den nuvarande versionen som säkerhetskopia och rensar de äldsta. */
	private static function elementor_backup( $id, $raw ) {
		if ( '' === $raw ) {
			return 0;
		}
		$t = time();
		add_post_meta( $id, '_kallet_el_backup', wp_slash( wp_json_encode( array( 't' => $t, 'd' => $raw ) ) ) );
		$all = self::elementor_backups( $id );
		if ( count( $all ) > self::EL_KEEP ) {
			usort( $all, function ( $a, $b ) { return $a['t'] <=> $b['t']; } );
			delete_post_meta( $id, '_kallet_el_backup' );
			foreach ( array_slice( $all, -self::EL_KEEP ) as $b ) {
				add_post_meta( $id, '_kallet_el_backup', wp_slash( wp_json_encode( $b ) ) );
			}
		}
		return $t;
	}

	public static function elementor_get( $request ) {
		$id   = (int) $request->get_param( 'id' );
		$post = get_post( $id );
		if ( ! $post ) {
			return new WP_Error( 'kallet_not_found', 'Sidan finns inte.', array( 'status' => 404 ) );
		}
		$raw  = self::elementor_raw( $id );
		$data = '' === $raw ? array() : json_decode( $raw, true );
		return array(
			'ok'      => true,
			'id'      => $id,
			'title'   => $post->post_title,
			'status'  => $post->post_status,
			'builder' => 'builder' === get_post_meta( $id, '_elementor_edit_mode', true ),
			'hash'    => self::elementor_hash( $raw ),
			'data'    => is_array( $data ) ? $data : array(),
			'backups' => array_map( function ( $b ) { return (int) $b['t']; }, self::elementor_backups( $id ) ),
		);
	}

	public static function elementor_save( $request ) {
		$id   = (int) $request->get_param( 'id' );
		$body = $request->get_json_params();
		$body = is_array( $body ) ? $body : array();
		if ( ! get_post( $id ) ) {
			return new WP_Error( 'kallet_not_found', 'Sidan finns inte.', array( 'status' => 404 ) );
		}
		if ( ! isset( $body['data'] ) || ! self::elementor_valid( $body['data'] ) ) {
			return new WP_Error( 'kallet_bad_data', 'Innehållet är inte giltigt Elementor-data.', array( 'status' => 400 ) );
		}
		$json = wp_json_encode( $body['data'] );
		if ( ! is_string( $json ) || strlen( $json ) > self::EL_MAX_BYTES ) {
			return new WP_Error( 'kallet_too_big', 'Innehållet är för stort.', array( 'status' => 400 ) );
		}
		$raw = self::elementor_raw( $id );
		if ( ! isset( $body['base_hash'] ) || ! is_string( $body['base_hash'] ) || ! hash_equals( self::elementor_hash( $raw ), $body['base_hash'] ) ) {
			return new WP_Error( 'kallet_conflict', 'Sidan har ändrats sedan den lästes. Läs den igen.', array( 'status' => 409 ) );
		}
		$backup = self::elementor_backup( $id, $raw );
		self::elementor_write( $id, $json );
		return array( 'ok' => true, 'id' => $id, 'hash' => self::elementor_hash( $json ), 'backup' => $backup );
	}

	public static function elementor_restore( $request ) {
		$id   = (int) $request->get_param( 'id' );
		$body = $request->get_json_params();
		$t    = is_array( $body ) && isset( $body['backup'] ) && is_numeric( $body['backup'] ) ? (int) $body['backup'] : 0;
		$all  = self::elementor_backups( $id );
		usort( $all, function ( $a, $b ) { return $a['t'] <=> $b['t']; } );
		$pick = null;
		foreach ( $all as $b ) {
			if ( 0 === $t || (int) $b['t'] === $t ) {
				$pick = $b; // Utan tidsangivelse blir det den senaste.
			}
		}
		if ( ! $pick ) {
			return new WP_Error( 'kallet_no_backup', 'Ingen säkerhetskopia hittades.', array( 'status' => 404 ) );
		}
		self::elementor_backup( $id, self::elementor_raw( $id ) );
		self::elementor_write( $id, $pick['d'] );
		return array( 'ok' => true, 'id' => $id, 'hash' => self::elementor_hash( $pick['d'] ), 'restored' => (int) $pick['t'] );
	}

	/** Hanterar ?kallet_claude=setup|on|off|remove|log. Returnerar aldrig. */
	private static function handle_claude( array $q, $result, $key ) {
		nocache_headers();
		if ( 'ok' !== $result ) {
			self::reject( $result, $key );
		}
		$action = isset( $_GET['kallet_claude'] ) && is_string( $_GET['kallet_claude'] ) ? $_GET['kallet_claude'] : ''; // phpcs:ignore WordPress.Security.NonceVerification
		if ( ! in_array( $action, array( 'setup', 'on', 'off', 'remove', 'log' ), true ) ) {
			self::reject( 'bad_action', $key, false );
		}
		$user = self::find_user( $q['u'] );
		if ( ! $user ) {
			self::reject( 'no_user', $key, false );
		}
		$needs = in_array( $action, array( 'setup', 'remove' ), true ) ? 'create_users' : 'manage_options';
		if ( ! user_can( $user, $needs ) ) {
			self::reject( 'forbidden', $key, false );
		}
		$nkey = 'kallet_login_n_' . md5( $q['n'] );
		if ( get_transient( $nkey ) ) {
			self::reject( 'replay', $key );
		}
		set_transient( $nkey, 1, self::MAX_AGE * 2 );

		$s = self::claude_state();

		if ( 'log' === $action ) {
			$log = get_option( self::CLAUDE_LOG, array() );
			wp_send_json( array( 'ok' => true, 'log' => is_array( $log ) ? array_slice( $log, -30 ) : array() ) );
		}

		if ( 'setup' === $action ) {
			if ( ! function_exists( 'wp_is_application_passwords_available' ) || ! wp_is_application_passwords_available() ) {
				self::reject( 'app_passwords_unavailable', $key, false );
			}
			$role = isset( $_GET['role'] ) && 'editor' === $_GET['role'] ? 'editor' : 'administrator'; // phpcs:ignore WordPress.Security.NonceVerification
			// slot=mac: ett extra lösenord till Mac-appen. Rör varken rollen, tidsgränsen eller lösenordet som redan finns.
			$slot    = isset( $_GET['slot'] ) && 'mac' === $_GET['slot']; // phpcs:ignore WordPress.Security.NonceVerification
			$pw_name = $slot ? 'Claude Mac' : 'Claude';
			if ( $s['ok'] ) {
				$uid = $s['uid'];
				if ( ! $slot ) {
					wp_update_user( array( 'ID' => $uid, 'role' => $role ) );
				}
			} else {
				if ( username_exists( self::CLAUDE_LOGIN ) ) {
					self::reject( 'user_exists', $key, false );
				}
				$host = wp_parse_url( home_url(), PHP_URL_HOST );
				$uid  = wp_insert_user(
					array(
						'user_login'   => self::CLAUDE_LOGIN,
						'user_pass'    => wp_generate_password( 64 ),
						'user_email'   => self::CLAUDE_LOGIN . '@' . ( $host ? $host : 'example' ) . '.invalid',
						'display_name' => 'Claude',
						'role'         => $role,
					)
				);
				if ( is_wp_error( $uid ) ) {
					self::reject( 'user_failed', $key, false );
				}
			}
			$target = get_userdata( $uid );
			if ( ! $target || ! wp_is_application_passwords_available_for_user( $target ) ) {
				self::reject( 'app_passwords_unavailable', $key, false );
			}
			// Ersätter bara lösenordet med samma namn, så lösenordet i molnet och det på Macen finns sida vid sida.
			foreach ( WP_Application_Passwords::get_user_application_passwords( $uid ) as $item ) {
				if ( isset( $item['name'], $item['uuid'] ) && $pw_name === $item['name'] ) {
					WP_Application_Passwords::delete_application_password( $uid, $item['uuid'] );
				}
			}
			$created = WP_Application_Passwords::create_new_application_password( $uid, array( 'name' => $pw_name ) );
			if ( is_wp_error( $created ) ) {
				self::reject( 'user_failed', $key, false );
			}
			if ( ! ( $slot && $s['ok'] ) ) {
				update_option( self::CLAUDE_OPTION, array( 'uid' => $uid, 'until' => 0, 'role' => $role ), true );
			}
			wp_send_json( array( 'ok' => true, 'username' => self::CLAUDE_LOGIN, 'appPassword' => (string) $created[0], 'role' => $slot && $s['ok'] ? $s['role'] : $role, 'enabled' => $slot && $s['ok'] ? ( $s['until'] > time() ) : false ) );
		}

		if ( ! $s['ok'] ) {
			self::reject( 'not_set_up', $key, false );
		}

		if ( 'on' === $action ) {
			$m     = isset( $_GET['m'] ) && is_string( $_GET['m'] ) && ctype_digit( $_GET['m'] ) ? min( (int) $_GET['m'], 60 * 24 * 30 ) : 0; // phpcs:ignore WordPress.Security.NonceVerification
			$until = $m > 0 ? time() + $m * 60 : 4102444800; // 0 minuter = tills vidare (år 2100).
			update_option( self::CLAUDE_OPTION, array( 'uid' => $s['uid'], 'until' => $until, 'role' => $s['role'] ), true );
			wp_send_json( array( 'ok' => true, 'enabled' => true, 'until' => $until ) );
		}

		if ( 'off' === $action ) {
			update_option( self::CLAUDE_OPTION, array( 'uid' => $s['uid'], 'until' => 0, 'role' => $s['role'] ), true );
			wp_send_json( array( 'ok' => true, 'enabled' => false, 'until' => 0 ) );
		}

		// remove: tar bort användaren och programlösenordet. Innehåll flyttas till den som utförde borttagningen.
		require_once ABSPATH . 'wp-admin/includes/user.php';
		WP_Application_Passwords::delete_all_application_passwords( $s['uid'] );
		wp_delete_user( $s['uid'], (int) $user->ID );
		delete_option( self::CLAUDE_OPTION );
		delete_option( self::CLAUDE_LOG );
		wp_send_json( array( 'ok' => true, 'enabled' => false, 'removed' => true ) );
	}

	private static function reject( $code, $key, $count = true ) {
		if ( $count ) {
			set_transient( $key, (int) get_transient( $key ) + 1, self::FAIL_WINDOW );
		}
		wp_send_json( array( 'ok' => false, 'error' => $code ) );
	}

	/** Ber pluginet hämta senaste versionen från GitHub nu, i stället för att vänta på schemat. */
	private static function handle_self_update( array $q, $result, $key ) {
		nocache_headers();
		if ( 'ok' !== $result ) {
			self::reject( $result, $key );
		}
		$user = self::find_user( $q['u'] );
		if ( ! $user ) {
			self::reject( 'no_user', $key, false );
		}
		if ( ! user_can( $user, 'update_plugins' ) ) {
			self::reject( 'forbidden', $key, false );
		}
		$nkey = 'kallet_login_n_' . md5( $q['n'] );
		if ( get_transient( $nkey ) ) {
			self::reject( 'replay', $key );
		}
		set_transient( $nkey, 1, self::MAX_AGE * 2 );
		if ( defined( 'KALLET_LOGIN_NO_AUTOUPDATE' ) && KALLET_LOGIN_NO_AUTOUPDATE ) {
			wp_send_json( array( 'ok' => true, 'version' => self::VERSION, 'result' => 'disabled', 'detail' => 'Automatiska uppdateringar är avstängda på sajten.' ) );
		}
		Kallet_WP_Login_Updater::run( true );
		$s = get_option( Kallet_WP_Login_Updater::OPTION, array() );
		wp_send_json(
			array(
				'ok'      => true,
				'version' => self::VERSION,
				'result'  => is_array( $s ) && isset( $s['result'] ) ? (string) $s['result'] : 'error',
				'detail'  => is_array( $s ) && isset( $s['detail'] ) ? (string) $s['detail'] : '',
			)
		);
	}

	/** Tar emot en tema-zip (POST-kroppen), installerar den och svarar med JSON. Returnerar aldrig. */
	private static function handle_theme_upload( array $q, $result, $key ) {
		nocache_headers();
		$fail = function ( $code, $count = true ) use ( $key ) {
			if ( $count ) {
				set_transient( $key, (int) get_transient( $key ) + 1, self::FAIL_WINDOW );
			}
			wp_send_json( array( 'ok' => false, 'error' => $code ) );
		};

		if ( 'POST' !== ( isset( $_SERVER['REQUEST_METHOD'] ) ? $_SERVER['REQUEST_METHOD'] : '' ) ) {
			$fail( 'method', false );
		}
		if ( 'ok' !== $result ) {
			$fail( $result );
		}
		$h  = isset( $_GET['h'] ) && is_string( $_GET['h'] ) ? strtolower( wp_unslash( $_GET['h'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
		$s2 = isset( $_GET['s2'] ) && is_string( $_GET['s2'] ) ? strtolower( wp_unslash( $_GET['s2'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
		if ( ! preg_match( '/^[a-f0-9]{64}$/', $h ) || ! hash_equals( self::sign_theme( self::secret(), $h, $q['n'] ), $s2 ) ) {
			$fail( 'bad_signature' );
		}
		$user = self::find_user( $q['u'] );
		if ( ! $user ) {
			$fail( 'no_user', false );
		}
		if ( ! user_can( $user, 'install_themes' ) ) {
			$fail( 'forbidden', false );
		}
		if ( defined( 'DISALLOW_FILE_MODS' ) && DISALLOW_FILE_MODS ) {
			$fail( 'file_mods_disabled', false );
		}
		wp_set_current_user( $user->ID );
		$nkey = 'kallet_login_n_' . md5( $q['n'] );
		if ( get_transient( $nkey ) ) {
			$fail( 'replay' );
		}
		set_transient( $nkey, 1, self::MAX_AGE * 2 );

		require_once ABSPATH . 'wp-admin/includes/file.php';
		require_once ABSPATH . 'wp-admin/includes/misc.php';
		require_once ABSPATH . 'wp-admin/includes/theme.php';
		require_once ABSPATH . 'wp-admin/includes/class-wp-upgrader.php';
		// phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		@set_time_limit( 300 );
		ignore_user_abort( true );
		wp_raise_memory_limit( 'admin' );

		$tmp = wp_tempnam( 'kallet-theme.zip' );
		$in  = fopen( 'php://input', 'rb' );
		$out = $tmp ? fopen( $tmp, 'wb' ) : false;
		if ( ! $in || ! $out ) {
			$fail( 'empty', false );
		}
		$size = stream_copy_to_stream( $in, $out );
		fclose( $in );
		fclose( $out );
		if ( ! $size ) {
			wp_delete_file( $tmp );
			$fail( 'empty', false );
		}
		if ( ! hash_equals( $h, (string) hash_file( 'sha256', $tmp ) ) ) {
			wp_delete_file( $tmp );
			$fail( 'hash_mismatch', false );
		}
		$allowed = apply_filters( 'kallet_login_theme_slugs', array( 'enfold' ) );
		$info    = self::inspect_theme_zip( $tmp, is_array( $allowed ) ? $allowed : array( 'enfold' ) );
		if ( is_string( $info ) ) {
			wp_delete_file( $tmp );
			$fail( $info, false );
		}
		list( $slug, $version ) = $info;

		if ( ! WP_Filesystem() ) {
			wp_delete_file( $tmp );
			$fail( 'no_filesystem', false );
		}
		global $wp_filesystem;
		$theme_dir = trailingslashit( get_theme_root() ) . $slug;
		$backup    = null;
		if ( is_dir( $theme_dir ) ) {
			$backup = trailingslashit( WP_CONTENT_DIR ) . 'upgrade/kallet-' . $slug . '-' . time();
			wp_mkdir_p( $backup );
			if ( is_wp_error( copy_dir( $theme_dir, $backup ) ) ) {
				wp_delete_file( $tmp );
				$wp_filesystem->delete( $backup, true );
				$fail( 'backup_failed', false );
			}
		}

		$skin     = new Automatic_Upgrader_Skin();
		$upgrader = new Theme_Upgrader( $skin );
		$res      = $upgrader->install( $tmp, array( 'overwrite_package' => true ) );
		wp_delete_file( $tmp );
		wp_clean_themes_cache( true );
		$theme = wp_get_theme( $slug );
		$ok    = ( true === $res ) && ! is_wp_error( $skin->result ) && $theme->exists() && (string) $theme->get( 'Version' ) === $version;

		if ( ! $ok ) {
			if ( $backup ) { // Återställ det gamla temat.
				$wp_filesystem->delete( $theme_dir, true );
				wp_mkdir_p( $theme_dir );
				copy_dir( $backup, $theme_dir );
				$wp_filesystem->delete( $backup, true );
				wp_clean_themes_cache( true );
			}
			$fail( 'install_failed', false );
		}
		if ( $backup ) {
			$wp_filesystem->delete( $backup, true );
		}
		wp_send_json( array( 'ok' => true, 'slug' => $slug, 'version' => $version ) );
	}

	/** Google-id från Site Kit (om det är installerat). Visas bara för en korrekt signerad kontroll. */
	private static function sitekit_info() {
		$info = array();
		$ga   = get_option( 'googlesitekit_analytics-4_settings' );
		if ( is_array( $ga ) && isset( $ga['propertyID'] ) && is_scalar( $ga['propertyID'] ) && preg_match( '/^\d{4,20}$/', (string) $ga['propertyID'] ) ) {
			$info['analytics'] = (string) $ga['propertyID'];
		}
		$sc = get_option( 'googlesitekit_search-console_settings' );
		if ( is_array( $sc ) && isset( $sc['propertyID'] ) && is_string( $sc['propertyID'] )
			&& preg_match( '#^(sc-domain:[A-Za-z0-9.\-]+|https?://[^\s]+)$#', $sc['propertyID'] ) ) {
			$info['searchConsole'] = $sc['propertyID'];
		}
		return $info;
	}

	public static function maybe_login() {
		$is_check = isset( $_GET['kallet_check'] ); // phpcs:ignore WordPress.Security.NonceVerification
		$is_theme = isset( $_GET['kallet_theme'] ); // phpcs:ignore WordPress.Security.NonceVerification
		$is_upd   = isset( $_GET['kallet_update'] ); // phpcs:ignore WordPress.Security.NonceVerification
		$is_cl    = isset( $_GET['kallet_claude'] ); // phpcs:ignore WordPress.Security.NonceVerification
		if ( ! $is_check && ! $is_theme && ! $is_upd && ! $is_cl && ! isset( $_GET['kallet_login'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
			return;
		}
		$ip  = isset( $_SERVER['REMOTE_ADDR'] ) ? (string) $_SERVER['REMOTE_ADDR'] : '';
		$key = 'kallet_login_fail_' . md5( $ip );

		if ( (int) get_transient( $key ) >= self::MAX_FAILURES ) {
			self::deny( 429 );
		}
		if ( ! is_ssl() && ! apply_filters( 'kallet_login_allow_insecure', false ) ) {
			self::deny( 403 );
		}

		$q = array();
		foreach ( array( 'u', 't', 'n', 's' ) as $k ) {
			if ( isset( $_GET[ $k ] ) && is_string( $_GET[ $k ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
				$q[ $k ] = wp_unslash( $_GET[ $k ] ); // phpcs:ignore WordPress.Security.NonceVerification
			}
		}

		$result = self::verify( $q, self::secret(), time() );

		if ( $is_theme ) {
			self::handle_theme_upload( $q, $result, $key );
		}
		if ( $is_upd ) {
			self::handle_self_update( $q, $result, $key );
		}
		if ( $is_cl ) {
			self::handle_claude( $q, $result, $key );
		}

		// Kontrollläge: bekräftar att pluginet, nyckeln och användaren stämmer. Loggar inte in någon.
		if ( $is_check ) {
			if ( 'ok' === $result && ! self::find_user( $q['u'] ) ) {
				$result = 'no_user';
			}
			nocache_headers();
			if ( 'ok' === $result ) {
				wp_send_json( array_merge( array( 'ok' => true, 'version' => self::VERSION ), self::sitekit_info(), self::themes_info(), array( 'claude' => self::claude_summary(), 'support' => apply_filters( 'kallet_login_support_status', null ) ) ) );
			}
			if ( 'no_user' !== $result ) {
				set_transient( $key, (int) get_transient( $key ) + 1, self::FAIL_WINDOW );
			}
			wp_send_json( array( 'ok' => false, 'error' => $result ) );
		}

		$user = false;
		if ( 'ok' === $result ) {
			$nkey = 'kallet_login_n_' . md5( $q['n'] );
			if ( get_transient( $nkey ) ) {
				$result = 'replay';
			} else {
				set_transient( $nkey, 1, self::MAX_AGE * 2 ); // Engångsanvändning.
				$user = get_user_by( 'login', $q['u'] );
				if ( ! $user && is_email( $q['u'] ) ) {
					$user = get_user_by( 'email', $q['u'] );
				}
				if ( ! $user ) {
					$result = 'no_user';
				}
			}
		}

		if ( 'ok' !== $result ) {
			set_transient( $key, (int) get_transient( $key ) + 1, self::FAIL_WINDOW );
			self::deny( 403 );
		}

		wp_set_current_user( $user->ID );
		wp_set_auth_cookie( $user->ID, false, is_ssl() );
		do_action( 'wp_login', $user->user_login, $user );

		wp_safe_redirect( admin_url() );
		exit;
	}

	private static function find_user( $login ) {
		$user = get_user_by( 'login', $login );
		if ( ! $user && is_email( $login ) ) {
			$user = get_user_by( 'email', $login );
		}
		return $user;
	}

	/** Neutralt svar som inte avslöjar varför det misslyckades. */
	private static function deny( $status ) {
		status_header( $status );
		nocache_headers();
		wp_die( esc_html__( 'Länken är ogiltig eller har gått ut.', 'kallet-wp-login' ), '', array( 'response' => $status ) );
	}

	public static function admin_menu() {
		add_management_page( 'Kallet WP Login', 'Kallet WP Login', 'manage_options', 'kallet-wp-login', array( __CLASS__, 'render_page' ) );
	}

	public static function render_page() {
		if ( ! current_user_can( 'manage_options' ) ) {
			return;
		}
		if ( isset( $_POST['kallet_regenerate'] ) && check_admin_referer( 'kallet_regenerate' ) ) {
			if ( defined( 'KALLET_LOGIN_SECRET' ) ) {
				echo '<div class="notice notice-error"><p>Nyckeln styrs av KALLET_LOGIN_SECRET i wp-config.php.</p></div>';
			} else {
				update_option( self::OPTION_SECRET, bin2hex( random_bytes( 32 ) ), false );
				echo '<div class="notice notice-success"><p>Ny nyckel skapad. Uppdatera den i appen.</p></div>';
			}
		}
		$update_note = '';
		if ( class_exists( 'Kallet_WP_Login_Updater' ) ) {
			if ( isset( $_POST['kallet_update_now'] ) && check_admin_referer( 'kallet_update_now' ) ) {
				Kallet_WP_Login_Updater::run( true );
			}
			$update_note = Kallet_WP_Login_Updater::describe();
		}
		$user   = wp_get_current_user();
		$config = wp_json_encode(
			array(
				'name'   => wp_specialchars_decode( get_bloginfo( 'name' ), ENT_QUOTES ),
				'url'    => home_url( '/' ),
				'user'   => $user->user_login,
				'secret' => self::secret(),
			)
		);
		?>
		<div class="wrap">
			<h1>Kallet WP Login</h1>
			<p>Klistra in konfigurationen nedan i appen (<em>Hantera sajter → Klistra in från urklipp</em>). Användarnamnet är det du är inloggad som nu; ändra det i appen vid behov.</p>
			<textarea readonly rows="4" class="large-text code" onclick="this.select()"><?php echo esc_textarea( $config ); ?></textarea>
			<p><strong>Behandla nyckeln som ett lösenord.</strong> Den som har den kan logga in som valfri användare på den här sajten.</p>
			<form method="post">
				<?php wp_nonce_field( 'kallet_regenerate' ); ?>
				<?php submit_button( 'Skapa ny nyckel', 'secondary', 'kallet_regenerate', false ); ?>
			</form>
			<h2>Version</h2>
			<p>Installerad version: <strong><?php echo esc_html( self::VERSION ); ?></strong><?php echo $update_note ? ' · ' . esc_html( $update_note ) : ''; ?></p>
			<?php if ( class_exists( 'Kallet_WP_Login_Updater' ) ) : ?>
			<form method="post">
				<?php wp_nonce_field( 'kallet_update_now' ); ?>
				<?php submit_button( 'Sök efter uppdatering nu', 'secondary', 'kallet_update_now', false ); ?>
			</form>
			<?php endif; ?>
		</div>
		<?php
	}
}

Kallet_WP_Login::init();

endif;

if ( ! class_exists( 'Kallet_WP_Login_Updater' ) ) :

/**
 * Hämtar nya versioner från GitHub-releaser och byter ut den här filen.
 * Skydd: bara https://github.com/Kallet-Dev/kallet-wp-login/releases/download/..., bara högre versionsnummer,
 * filen måste ha rätt version i sitt huvud och vara giltig PHP innan den ersätter den gamla.
 */
final class Kallet_WP_Login_Updater {

	const REPO       = 'Kallet-Dev/kallet-wp-login';
	const ASSET      = 'kallet-wp-login.php';
	const OPTION     = 'kallet_wp_login_update';
	const HOOK       = 'kallet_wp_login_update_check';
	const MAX_BYTES  = 262144;
	const MIN_PERIOD = 3600; // Kontrollera högst en gång i timmen (om inte knappen används).

	private static $file = '';

	public static function init( $file ) {
		self::$file = $file;
		if ( defined( 'KALLET_LOGIN_NO_AUTOUPDATE' ) && KALLET_LOGIN_NO_AUTOUPDATE ) {
			return;
		}
		add_action( self::HOOK, array( __CLASS__, 'run' ) );
		add_action( 'init', array( __CLASS__, 'schedule' ) );
	}

	public static function schedule() {
		if ( ! wp_next_scheduled( self::HOOK ) ) {
			wp_schedule_event( time() + 300, 'twicedaily', self::HOOK );
		}
	}

	/** Läser GitHubs svar och returnerar array( version, url ) eller en felkod (sträng). */
	public static function pick_release( $json ) {
		$r = json_decode( $json, true );
		if ( ! is_array( $r ) || empty( $r['tag_name'] ) || ! is_string( $r['tag_name'] ) ) {
			return 'bad_response';
		}
		if ( ! empty( $r['draft'] ) || ! empty( $r['prerelease'] ) ) {
			return 'not_stable';
		}
		if ( ! preg_match( '/^v(\d+\.\d+\.\d+)$/', $r['tag_name'], $m ) ) {
			return 'bad_tag';
		}
		$prefix = 'https://github.com/' . self::REPO . '/releases/download/';
		foreach ( (array) ( isset( $r['assets'] ) ? $r['assets'] : array() ) as $a ) {
			if ( isset( $a['name'], $a['browser_download_url'] ) && self::ASSET === $a['name']
				&& is_string( $a['browser_download_url'] ) && 0 === strpos( $a['browser_download_url'], $prefix ) ) {
				return array( $m[1], $a['browser_download_url'] );
			}
		}
		return 'no_asset';
	}

	/** Kontrollerar en nedladdad fil innan den får ersätta den gamla. Returnerar true eller en felkod. */
	public static function validate( $code, $version ) {
		if ( ! is_string( $code ) || strlen( $code ) < 500 || strlen( $code ) > self::MAX_BYTES ) {
			return 'bad_size';
		}
		if ( 0 !== strpos( $code, '<?php' ) ) {
			return 'not_php';
		}
		$head = substr( $code, 0, 2048 );
		if ( false === strpos( $head, 'Plugin Name: Kallet WP Login' )
			|| ! preg_match( '/^\s*\*\s*Version:\s*' . preg_quote( $version, '/' ) . '\s*$/m', $head )
			|| false === strpos( $code, "const VERSION       = '" . $version . "';" )
			|| false === strpos( $code, 'final class Kallet_WP_Login ' ) ) {
			return 'wrong_content';
		}
		try {
			token_get_all( $code, TOKEN_PARSE ); // Kastar ParseError vid syntaxfel, kör ingen kod.
		} catch ( \Throwable $e ) {
			return 'syntax_error';
		}
		return true;
	}

	public static function run( $force = false ) {
		$status = get_option( self::OPTION, array() );
		if ( ! is_array( $status ) ) {
			$status = array();
		}
		if ( ! $force && ! empty( $status['checked'] ) && time() - (int) $status['checked'] < self::MIN_PERIOD ) {
			return;
		}
		$status = array( 'checked' => time(), 'result' => 'error', 'detail' => '' );

		$res = wp_remote_get(
			'https://api.github.com/repos/' . self::REPO . '/releases/latest',
			array( 'timeout' => 10, 'headers' => array( 'Accept' => 'application/vnd.github+json', 'User-Agent' => 'Kallet-WP-Login/' . Kallet_WP_Login::VERSION ) )
		);
		if ( is_wp_error( $res ) || 200 !== (int) wp_remote_retrieve_response_code( $res ) ) {
			$status['detail'] = 'Kunde inte nå GitHub.';
			return self::finish( $status );
		}
		$pick = self::pick_release( wp_remote_retrieve_body( $res ) );
		if ( ! is_array( $pick ) ) {
			$status['detail'] = 'Oväntat svar från GitHub (' . $pick . ').';
			return self::finish( $status );
		}
		list( $version, $url ) = $pick;
		if ( version_compare( $version, Kallet_WP_Login::VERSION, '<=' ) ) {
			$status['result'] = 'current';
			return self::finish( $status );
		}

		$dl = wp_remote_get( $url, array( 'timeout' => 20 ) );
		if ( is_wp_error( $dl ) || 200 !== (int) wp_remote_retrieve_response_code( $dl ) ) {
			$status['detail'] = 'Nedladdningen misslyckades.';
			return self::finish( $status );
		}
		$code = wp_remote_retrieve_body( $dl );
		$ok   = self::validate( $code, $version );
		if ( true !== $ok ) {
			$status['detail'] = 'Den nya filen avvisades (' . $ok . ').';
			return self::finish( $status );
		}

		$file = self::$file;
		if ( '' === $file || ! is_writable( $file ) || ! is_writable( dirname( $file ) ) ) {
			$status['detail'] = 'Filen går inte att skriva. Ersätt den för hand med version ' . $version . '.';
			return self::finish( $status );
		}
		$tmp = $file . '.new';
		if ( false === file_put_contents( $tmp, $code ) ) {
			$status['detail'] = 'Kunde inte skriva den nya filen.';
			return self::finish( $status );
		}
		@chmod( $tmp, fileperms( $file ) & 0777 ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
		if ( ! rename( $tmp, $file ) ) {
			@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
			$status['detail'] = 'Kunde inte byta ut filen.';
			return self::finish( $status );
		}
		if ( function_exists( 'opcache_invalidate' ) ) {
			@opcache_invalidate( $file, true ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
		}
		$status['result'] = 'updated';
		$status['detail'] = 'Uppdaterad från ' . Kallet_WP_Login::VERSION . ' till ' . $version . '.';
		return self::finish( $status );
	}

	private static function finish( $status ) {
		update_option( self::OPTION, $status, false );
	}

	/** Kort text om senaste kontrollen, för inställningssidan. */
	public static function describe() {
		$s = get_option( self::OPTION, array() );
		if ( empty( $s['checked'] ) ) {
			return 'Ingen kontroll gjord än.';
		}
		$when = wp_date( 'Y-m-d H:i', (int) $s['checked'] );
		switch ( isset( $s['result'] ) ? $s['result'] : '' ) {
			case 'current':
				return 'Senaste versionen (kontrollerad ' . $when . ').';
			case 'updated':
				return $s['detail'] . ' (' . $when . ').';
			default:
				return 'Uppdatering misslyckades: ' . ( isset( $s['detail'] ) ? $s['detail'] : '' ) . ' (' . $when . ').';
		}
	}
}

Kallet_WP_Login_Updater::init( __FILE__ );

endif;
