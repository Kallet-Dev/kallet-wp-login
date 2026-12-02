<?php
// Kör: php tests/verify.php
define( 'ABSPATH', __DIR__ );
function add_action() {}
require __DIR__ . '/../plugin/kallet-wp-login.php';

$secret = 'testhemlighet';
$user   = 'test+x@example.com';
$ts     = '1700000000';
$nonce  = 'abc123';
$vector = 'b6f356a5ace9b82fdec08c0bd25909848618491620aeeb369bbf2624caec9e69'; // Samma som i Swift-testet.

$fail = 0;
function check( $name, $got, $want ) {
	global $fail;
	if ( $got !== $want ) { $fail++; echo "FAIL $name: " . var_export( $got, true ) . " != " . var_export( $want, true ) . "\n"; } else { echo "ok   $name\n"; }
}
$q = array( 'u' => $user, 't' => $ts, 'n' => $nonce, 's' => $vector );
$now = 1700000000;

check( 'vektor', Kallet_WP_Login::sign( $secret, $user, $ts, $nonce ), $vector );
check( 'giltig', Kallet_WP_Login::verify( $q, $secret, $now + 5 ), 'ok' );
check( 'utgången', Kallet_WP_Login::verify( $q, $secret, $now + 61 ), 'expired' );
check( 'framtid', Kallet_WP_Login::verify( $q, $secret, $now - 11 ), 'expired' );
check( 'fel nyckel', Kallet_WP_Login::verify( $q, 'annan', $now ), 'bad_signature' );
check( 'ändrad användare', Kallet_WP_Login::verify( array_merge( $q, array( 'u' => 'admin' ) ), $secret, $now ), 'bad_signature' );
check( 'saknas', Kallet_WP_Login::verify( array( 'u' => 'x' ), $secret, $now ), 'malformed' );
check( 'dålig nonce', Kallet_WP_Login::verify( array_merge( $q, array( 'n' => '!!' ) ), $secret, $now ), 'malformed' );
exit( $fail ? 1 : 0 );
