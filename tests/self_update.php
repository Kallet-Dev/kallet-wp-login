<?php
// Kör: php tests/self_update.php <ok|badkey|replay>
define( 'ABSPATH', __DIR__ );
define( 'KALLET_LOGIN_SECRET', str_repeat( 'k', 40 ) );
$case  = $argv[1] ?? 'ok';
$store = array();
$opts  = array();
function add_action() {}
function is_ssl() { return true; }
function apply_filters( $t, $v ) { return $v; }
function get_transient( $k ) { global $store; return $store[ $k ] ?? false; }
function set_transient( $k, $v ) { global $store; $store[ $k ] = $v; }
function get_option( $k, $d = false ) { global $opts; return $opts[ $k ] ?? $d; }
function update_option( $k, $v ) { global $opts; $opts[ $k ] = $v; }
function nocache_headers() {}
function status_header() {}
function wp_unslash( $v ) { return $v; }
function is_email( $v ) { return false; }
function is_wp_error( $v ) { return $v instanceof stdClass; }
function wp_remote_get() { return new stdClass(); }
function user_can( $u, $c ) { return true; }
function get_user_by( $f, $v ) { return 'admin' === $v ? (object) array( 'ID' => 1, 'user_login' => 'admin' ) : false; }
function wp_send_json( $d ) { echo json_encode( $d ), "\n"; exit( 0 ); }
function wp_die( $m ) { echo "DIE\n"; exit( 0 ); }
require __DIR__ . '/../plugin/kallet-wp-login.php';

$u = 'admin';
$t = (string) time();
$n = bin2hex( random_bytes( 8 ) );
$secret = 'badkey' === $case ? 'fel' : KALLET_LOGIN_SECRET;
$_GET = array( 'kallet_update' => '1', 'u' => $u, 't' => $t, 'n' => $n, 's' => Kallet_WP_Login::sign( $secret, $u, $t, $n ) );
if ( 'replay' === $case ) {
	set_transient( 'kallet_login_n_' . md5( $n ), 1 );
}
Kallet_WP_Login::maybe_login();
echo "RETURNED\n";
