# Kallet WP Login

Menyradsapp för macOS (och en webbapp för iPhone): välj en WordPress-sajt och bli inloggad i wp-admin med ett klick.

## Så fungerar det

Varje sajt har ett litet tillägg (`plugin/kallet-wp-login.php`) och en egen hemlig nyckel. När du väljer en sajt skapar appen en länk som är signerad med nyckeln (HMAC-SHA256) och öppnar den i webbläsaren. Pluginet kontrollerar signaturen och loggar in användaren.

- Länken gäller i 60 sekunder och kan bara användas en gång.
- Fungerar med 2FA, eftersom länken går förbi inloggningssidan.
- Kräver HTTPS på sajten. Efter 10 felaktiga försök från samma IP blockeras den i 5 minuter.
- Nyckeln gäller en sajt åt gången. Den som har den kan logga in som valfri användare på just den sajten, så behandla den som ett lösenord.
- Mac-appen sparar nycklarna i en fil som bara ditt användarkonto kan läsa (`~/Library/Application Support/KalletWPLogin/secrets.json`, rättigheter 0600), så macOS frågar aldrig om lösenord. Nycklar som sparats i nyckelringen av en äldre version flyttas dit automatiskt.
- Statusprickar i menyn: grön om sajten går att logga in på, röd annars (håll muspekaren över namnet för orsaken).

## Installera

**Mac-appen:** hämta `Kallet-WP-Login-mac.zip` från [Releases](../../releases/latest), packa upp, flytta *Kallet WP Login* till Program. Första gången: högerklicka → Öppna (appen är inte notariserad). Därefter uppdaterar den sig själv (menyn visar version och har *Sök efter uppdatering…*).

**Pluginet på en sajt:** hämta `kallet-wp-login.php` från samma release och lägg den i `wp-content/mu-plugins/` (eller som vanligt tillägg). Därefter uppdaterar den sig själv från GitHub-releaser. Stäng av med `define( 'KALLET_LOGIN_NO_AUTOUPDATE', true );` i wp-config.php. Gå sedan till **Verktyg → Kallet WP Login**, kopiera konfigurationen och klistra in den i appen (**Hantera sajter… → Klistra in från urklipp**).

**Pluginet på en ny sajt direkt från appen:** i *Hantera sajter…* fyller du i sajtens FTP-, FTPS- eller SFTP-uppgifter (server, användare, lösenord och mappen `wp-content/mu-plugins`, skriven som i ditt FTP-program) och klickar *Spara och installera pluginet*. Appen laddar upp pluginet som följer med i appen med macOS egen `curl`. Uppgifterna sparas bara på din Mac, i samma skyddade fil som nycklarna. SFTP är säkrast; vid första anslutningen frågar appen om du litar på servern. Klistra sedan in sajtens konfiguration som vanligt.

**iPhone:** `web/kallet-login.html` är webbappen. I Mac-appen: Hantera sajter → Kopiera alla, klistra in i webbappen.

## Hur uppdateringarna går till

1. Höj versionen i `VERSION` och i pluginets huvud (`Version:` och `const VERSION`). Samma nummer måste stå på båda ställena.
2. Pusha till `main`. GitHub Actions (`.github/workflows/release.yml`) kör testerna, bygger Mac-appen (Apple Silicon) och skapar releasen `vX.Y.Z` med `kallet-wp-login.php` och `Kallet-WP-Login-mac.zip`. En redan släppt version skrivs aldrig över.
3. Sajterna kontrollerar releasen två gånger per dygn via WP-cron, och Mac-appen vid start och var sjätte timme.

Pluginet byter bara ut sig själv om filen kommer från `github.com/Kallet-Dev/kallet-wp-login/releases/download/`, har ett högre versionsnummer, har rätt innehåll och är giltig PHP. Repot måste vara publikt för att sajterna ska kunna hämta uppdateringar utan inloggning.

## Tester

```sh
php tests/verify.php          # signaturkontroll
php tests/updater.php         # uppdateringens skydd
php tests/check_mode.php ok   # kontrolläget (ok, badkey, nouser, nocheck)
cd app && swift test          # appens länkbygge, samma testvektor
```

Båda sidor använder samma signaturvektor, så appen och pluginet kan inte glida isär utan att något går sönder.

## Bygga för hand

`scripts/build-app.sh` bygger `build/Kallet WP Login.app` (Command Line Tools räcker).
