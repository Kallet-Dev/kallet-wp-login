<?php
/**
 * Plugin Name: Kallet WP Login
 * Description: Tar emot signerade engångslänkar från menyradsappen Kallet WP Login och loggar in en användare i wp-admin.
 * Version: 0.2.0
 * Requires PHP: 7.4
 * License: GPL-2.0-or-later
 *
 * Fungerar både som vanligt tillägg och som mu-plugin (lägg filen i wp-content/mu-plugins/).
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

if ( ! class_exists( 'Kallet_WP_Login' ) ) :

final class Kallet_WP_Login {

	const OPTION_SECRET = 'kallet_wp_login_secret';
	const VERSION       = '0.2.0';
	const MAX_AGE       = 60;  // Sekunder en länk gäller.
	const MAX_FUTURE    = 10;  // Tillåten klockavvikelse framåt.
	const MAX_FAILURES  = 10;  // Misslyckade försök per IP och fönster.
	const FAIL_WINDOW   = 300; // Sekunder.

	public static function init() {
		add_action( 'init', array( __CLASS__, 'maybe_login' ), 1 );
		add_action( 'admin_menu', array( __CLASS__, 'admin_menu' ) );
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

	public static function maybe_login() {
		$is_check = isset( $_GET['kallet_check'] ); // phpcs:ignore WordPress.Security.NonceVerification
		if ( ! $is_check && ! isset( $_GET['kallet_login'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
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

		// Kontrollläge: bekräftar att pluginet, nyckeln och användaren stämmer. Loggar inte in någon.
		if ( $is_check ) {
			if ( 'ok' === $result && ! self::find_user( $q['u'] ) ) {
				$result = 'no_user';
			}
			nocache_headers();
			if ( 'ok' === $result ) {
				wp_send_json( array( 'ok' => true, 'version' => self::VERSION ) );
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
		</div>
		<?php
	}
}

Kallet_WP_Login::init();

endif;
