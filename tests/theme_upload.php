<?php
// Kör: php tests/theme_upload.php   Kontrollerar signatur och granskning av tema-zip.
define( 'ABSPATH', __DIR__ );
function add_action() {}
require __DIR__ . '/../plugin/kallet-wp-login.php';

$fail = 0;
function check( $label, $cond ) { global $fail; echo ( $cond ? 'ok   ' : 'FAIL ' ), $label, "\n"; if ( ! $cond ) { $fail++; } }

function make_zip( array $files ) {
	$p = tempnam( sys_get_temp_dir(), 'kz' );
	$z = new ZipArchive();
	$z->open( $p, ZipArchive::OVERWRITE );
	foreach ( $files as $n => $c ) { $z->addFromString( $n, $c ); }
	$z->close();
	return $p;
}
$css = "/*\nTheme Name: Enfold\nVersion: 7.1.2\n*/";
$allowed = array( 'enfold' );

check( 'signatur är hex 64', 64 === strlen( Kallet_WP_Login::sign_theme( 'k', str_repeat( 'a', 64 ), 'nonce123' ) ) );
check( 'signatur beror på hash', Kallet_WP_Login::sign_theme( 'k', str_repeat( 'a', 64 ), 'n' ) !== Kallet_WP_Login::sign_theme( 'k', str_repeat( 'b', 64 ), 'n' ) );
check( 'signatur beror på nonce', Kallet_WP_Login::sign_theme( 'k', str_repeat( 'a', 64 ), 'n1' ) !== Kallet_WP_Login::sign_theme( 'k', str_repeat( 'a', 64 ), 'n2' ) );

$good = make_zip( array( 'enfold/style.css' => $css, 'enfold/functions.php' => '<?php' ) );
check( 'giltig zip ger slug och version', array( 'enfold', '7.1.2' ) === Kallet_WP_Login::inspect_theme_zip( $good, $allowed ) );
check( '__MACOSX hoppas över', array( 'enfold', '7.1.2' ) === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'enfold/style.css' => $css, '__MACOSX/enfold/._style.css' => 'x' ) ), $allowed ) );
check( 'annat tema nekas', 'slug_not_allowed' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'twentytwenty/style.css' => $css ) ), $allowed ) );
check( 'två toppmappar nekas', 'bad_zip' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'enfold/style.css' => $css, 'evil/x.php' => '<?php' ) ), $allowed ) );
check( 'sökvägsglipp nekas', 'bad_zip' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'enfold/style.css' => $css, 'enfold/../../x.php' => '<?php' ) ), $allowed ) );
check( 'saknad style.css nekas', 'bad_zip' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'enfold/functions.php' => '<?php' ) ), $allowed ) );
check( 'ingen zip nekas', 'bad_zip' === Kallet_WP_Login::inspect_theme_zip( __FILE__, $allowed ) );
check( 'filer direkt i roten nekas', 'bad_zip' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'style.css' => $css ) ), $allowed ) || 'slug_not_allowed' === Kallet_WP_Login::inspect_theme_zip( make_zip( array( 'style.css' => $css ) ), $allowed ) );
exit( $fail ? 1 : 0 );
