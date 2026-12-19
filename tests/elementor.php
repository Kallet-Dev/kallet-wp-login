<?php
// Kör: php tests/elementor.php <ok|conflict|off|other|invalid|restore|nobackup>
define( 'ABSPATH', __DIR__ );
define( 'KALLET_LOGIN_SECRET', str_repeat( 'k', 40 ) );
$case  = $argv[1] ?? 'ok';
$opts  = array( 'kallet_wp_login_claude' => array( 'uid' => 7, 'until' => 'off' === $case ? 0 : time() + 600, 'role' => 'administrator' ) );
$meta  = array( '_elementor_data' => array( json_encode( array( array( 'id' => 'a1', 'elType' => 'section', 'elements' => array() ) ) ) ) );
$cur   = 'other' === $case ? 8 : 7;
class WP_Error { public $code; function __construct( $c = '', $m = '', $d = array() ) { $this->code = $c; $this->data = $d; } }
class Req { public $p; public $j; function __construct( $p, $j ) { $this->p = $p; $this->j = $j; } function get_param( $k ) { return $this->p[ $k ] ?? null; } function get_json_params() { return $this->j; } }
function add_action() {}
function get_option( $k, $d = false ) { global $opts; return $opts[ $k ] ?? $d; }
function get_userdata( $id ) { return 7 === $id ? (object) array( 'ID' => 7 ) : false; }
function get_current_user_id() { global $cur; return $cur; }
function current_user_can() { return true; }
function get_post( $id ) { return (object) array( 'post_title' => 'Test', 'post_status' => 'publish' ); }
function get_post_meta( $id, $k, $single = false ) { global $meta; $v = $meta[ $k ] ?? array(); return $single ? ( $v[0] ?? '' ) : $v; }
function update_post_meta( $id, $k, $v ) { global $meta; $meta[ $k ] = array( $v ); }
function add_post_meta( $id, $k, $v ) { global $meta; $meta[ $k ][] = $v; }
function delete_post_meta( $id, $k ) { global $meta; unset( $meta[ $k ] ); }
function clean_post_cache() {}
function wp_slash( $v ) { return $v; }
function wp_json_encode( $v ) { return json_encode( $v ); }
require __DIR__ . '/../plugin/kallet-wp-login.php';

$req0 = new Req( array( 'id' => 5 ), null );
$out  = function ( $r ) { echo is_object( $r ) && isset( $r->code ) ? 'ERR ' . $r->code : json_encode( $r ), "\n"; };
if ( ! Kallet_WP_Login::elementor_permission( $req0 ) ) { echo "DENIED\n"; exit( 0 ); }
$got  = Kallet_WP_Login::elementor_get( $req0 );
$new  = array( array( 'id' => 'a1', 'elType' => 'section', 'elements' => array( array( 'id' => 'b2', 'elType' => 'widget' ) ) ) );
if ( 'invalid' === $case ) { $new = array( array( 'foo' => 1 ) ); }
$hash = 'conflict' === $case ? 'x' : $got['hash'];
if ( 'restore' === $case || 'nobackup' === $case ) {
	if ( 'restore' === $case ) { Kallet_WP_Login::elementor_save( new Req( array( 'id' => 5 ), array( 'data' => $new, 'base_hash' => $hash ) ), null ); }
	$r = Kallet_WP_Login::elementor_restore( new Req( array( 'id' => 5 ), array() ) );
	$d = json_decode( $meta['_elementor_data'][0], true );
	echo is_array( $r ) ? 'restored ' . count( $d[0]['elements'] ) . "\n" : 'ERR ' . $r->code . "\n";
	exit( 0 );
}
$r = Kallet_WP_Login::elementor_save( new Req( array( 'id' => 5 ), array( 'data' => $new, 'base_hash' => $hash ) ) );
if ( is_array( $r ) ) { echo 'saved backups=' . count( $meta['_kallet_el_backup'] ?? array() ) . ' widgets=' . count( json_decode( $meta['_elementor_data'][0], true )[0]['elements'] ) . "\n"; } else { $out( $r ); }
