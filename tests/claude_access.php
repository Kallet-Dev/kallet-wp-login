<?php
// Kör: php tests/claude_access.php <on|off|notsetup|badrole|gate_off|gate_on|gate_other>
define( 'ABSPATH', __DIR__ );
define( 'KALLET_LOGIN_SECRET', str_repeat( 'k', 40 ) );
$case  = $argv[1] ?? 'on';
$store = array();
$opts  = array();
if ( 'notsetup' !== $case ) {
	$opts['kallet_wp_login_claude'] = array( 'uid' => 7, 'until' => 'gate_on' === $case ? time() + 600 : 0, 'role' => 'administrator' );
}
class WP_Error { public $codes = array(); function add( $c, $m ) { $this->codes[] = $c; } }
function add_action() {}
function is_ssl() { return true; }
function apply_filters( $t, $v ) { return $v; }
function get_transient( $k ) { global $store; return $store[ $k ] ?? false; }
function set_transient( $k, $v ) { global $store; $store[ $k ] = $v; }
function get_option( $k, $d = false ) { global $opts; return $opts[ $k ] ?? $d; }
function update_option( $k, $v ) { global $opts; $opts[ $k ] = $v; }
function get_userdata( $id ) { return 7 === $id ? (object) array( 'ID' => 7 ) : false; }
function nocache_headers() {}
function status_header() {}
function wp_unslash( $v ) { return $v; }
function is_email( $v ) { return false; }
function user_can( $u, $c ) { return 'badrole' !== $GLOBALS['case']; }
function get_user_by( $f, $v ) { return 'admin' === $v ? (object) array( 'ID' => 1, 'user_login' => 'admin' ) : false; }
function wp_send_json( $d ) { echo json_encode( $d ), "\n"; exit( 0 ); }
function wp_die( $m ) { echo "DIE\n"; exit( 0 ); }
require __DIR__ . '/../plugin/kallet-wp-login.php';

if ( 0 === strpos( $case, 'gate_' ) ) {
	$user = (object) array( 'ID' => 'gate_other' === $case ? 8 : 7 );
	$err  = Kallet_WP_Login::claude_gate( new WP_Error(), $user );
	echo json_encode( array( 'blocked' => count( $err->codes ) > 0 ) ), "\n";
	exit( 0 );
}
$u = 'admin';
$t = (string) time();
$n = bin2hex( random_bytes( 8 ) );
$_GET = array( 'kallet_claude' => 'badrole' === $case || 'notsetup' === $case ? 'off' : $case, 'm' => '60', 'u' => $u, 't' => $t, 'n' => $n, 's' => Kallet_WP_Login::sign( KALLET_LOGIN_SECRET, $u, $t, $n ) );
if ( 'notsetup' === $case ) { $_GET['kallet_claude'] = 'on'; }
Kallet_WP_Login::maybe_login();
echo "RETURNED\n";
