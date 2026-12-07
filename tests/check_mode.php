<?php
// Kör: php tests/check_mode.php   (en sak per körning, som WordPress gör per förfrågan)
// Argument: ok | badkey | nouser | nocheck
define( 'ABSPATH', __DIR__ );
define( 'KALLET_LOGIN_SECRET', str_repeat( 'k', 40 ) );
$case = $argv[1] ?? 'ok';
$store = array();
function add_action() {}
function is_ssl() { return true; }
function apply_filters( $t, $v ) { return $v; }
function get_transient( $k ) { global $store; return $store[ $k ] ?? false; }
function set_transient( $k, $v ) { global $store; $store[ $k ] = $v; }
function nocache_headers() {}
function wp_get_themes() { return array( 'enfold' => new class { function get( $k ) { return '7.1.2'; } } ); }
function get_stylesheet() { return 'enfold'; }
function get_option( $k, $d = false ) { return 'googlesitekit_analytics-4_settings' === $k ? array( 'propertyID' => '123456789' ) : ( 'googlesitekit_search-console_settings' === $k ? array( 'propertyID' => 'sc-domain:example.com' ) : $d ); }
function status_header() {}
function wp_unslash( $v ) { return $v; }
function is_email( $v ) { return false; }
function get_user_by( $f, $v ) { return 'admin' === $v ? (object) array( 'ID' => 1, 'user_login' => 'admin' ) : false; }
function wp_send_json( $d ) { echo json_encode( $d ), "\n"; exit( 0 ); }
function wp_die( $m ) { echo "DIE\n"; exit( 0 ); }
require __DIR__ . '/../plugin/kallet-wp-login.php';

$u = 'nouser' === $case ? 'ghost' : 'admin';
$t = (string) time();
$n = bin2hex( random_bytes( 8 ) );
$secret = 'badkey' === $case ? 'fel' : KALLET_LOGIN_SECRET;
$_GET = array( 'kallet_check' => '1', 'u' => $u, 't' => $t, 'n' => $n, 's' => Kallet_WP_Login::sign( $secret, $u, $t, $n ) );
if ( 'nocheck' === $case ) { $_GET = array(); }
Kallet_WP_Login::maybe_login();
echo "RETURNED\n"; // nocheck: gör ingenting
