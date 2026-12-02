<?php
// Kör: php tests/updater.php   Testar uppdateringens skydd (inga nätverksanrop).
define( 'ABSPATH', __DIR__ );
function add_action() {}
require __DIR__ . '/../plugin/kallet-wp-login.php';
$U = 'Kallet_WP_Login_Updater';

$fail = 0;
function check( $name, $got, $want ) {
	global $fail;
	if ( $got !== $want ) { $fail++; echo "FAIL $name: " . var_export( $got, true ) . " != " . var_export( $want, true ) . "\n"; } else { echo "ok   $name\n"; }
}

$pre  = 'https://github.com/Kallet-Dev/kallet-wp-login/releases/download/v9.9.9/kallet-wp-login.php';
$rel  = function ( $o = array() ) use ( $pre ) {
	return json_encode( array_merge( array( 'tag_name' => 'v9.9.9', 'draft' => false, 'prerelease' => false,
		'assets' => array( array( 'name' => 'kallet-wp-login.php', 'browser_download_url' => $pre ) ) ), $o ) );
};
check( 'release ok', $U::pick_release( $rel() ), array( '9.9.9', $pre ) );
check( 'prerelease', $U::pick_release( $rel( array( 'prerelease' => true ) ) ), 'not_stable' );
check( 'dålig tagg', $U::pick_release( $rel( array( 'tag_name' => 'latest' ) ) ), 'bad_tag' );
check( 'annan värd', $U::pick_release( $rel( array( 'assets' => array( array( 'name' => 'kallet-wp-login.php', 'browser_download_url' => 'https://evil.example/kallet-wp-login.php' ) ) ) ) ), 'no_asset' );
check( 'fel filnamn', $U::pick_release( $rel( array( 'assets' => array( array( 'name' => 'x.php', 'browser_download_url' => $pre ) ) ) ) ), 'no_asset' );
check( 'skräp', $U::pick_release( 'inte json' ), 'bad_response' );

// Den riktiga pluginfilen ska godkännas som sin egen version, men avvisas som en annan.
$self = file_get_contents( __DIR__ . '/../plugin/kallet-wp-login.php' );
$v    = Kallet_WP_Login::VERSION;
check( 'egen fil ok', $U::validate( $self, $v ), true );
check( 'fel version', $U::validate( $self, '9.9.9' ), 'wrong_content' );
check( 'inte php', $U::validate( str_repeat( 'x', 600 ), $v ), 'not_php' );
check( 'för liten', $U::validate( '<?php', $v ), 'bad_size' );
check( 'syntaxfel', $U::validate( $self . "\nfunction {{{ ", $v ), 'syntax_error' );
exit( $fail ? 1 : 0 );
