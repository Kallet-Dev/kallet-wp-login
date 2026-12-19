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

**Ny sajt i ett steg:** i *Hantera sajter…* fyller du i Namn, Adress och Användare (WordPress-användaren) och öppnar *Installera pluginet från appen*. Där anger du webbhotellets SFTP-, FTPS- eller FTP-uppgifter. *Hitta mappen* letar upp rätt `wp-content` via SFTP, och *Webbhotell* återanvänder uppgifter och lösenord för sajter på samma hotell. Klicka *Spara sajten och installera pluginet*. Appen laddar upp pluginet och skapar en slumpad nyckel som läggs på sajten i filen `mu-plugins/kallet-wp-login-key.php` (konstanten `KALLET_LOGIN_SECRET`), och sparar sajten. Du behöver inte kopiera något från WordPress. Finns konstanten redan i `wp-config.php` har den företräde och nyckeln stämmer inte, så använd då den vanliga vägen ovan. SFTP körs med macOS `ssh` och FTP/FTPS med `curl`. Uppgifterna sparas bara på din Mac, i samma skyddade fil som nycklarna. Vid första SFTP-anslutningen frågar appen om du litar på servern.

**Search Console och Analytics:** varje sajt i menyn har en undermeny med *Logga in i WordPress*, *Search Console* och *Analytics*, som öppnar rätt sajt i din webbläsare. Har sajten Site Kit läser pluginet Google-id:n därifrån och appen sparar dem av sig själv. Annars kan du skriva Analytics-id (siffrorna från GA4) och Search Console-egenskap under *Hantera sajter…*. Utan Search Console-egenskap används sajtens adress (URL-prefix). Ligger sajten som domänegenskap skriver du `sc-domain:exempel.se` i fältet. Visar Google "Du har inte åtkomst" är du inloggad med fel Google-konto: byt konto uppe till höger. Undermenyn kan stängas av i *Hantera sajter…*, då blir ett klick på sajten direkt inloggning.

**Uppdatera Enfold på många sajter:** välj *Uppdatera tema…* i menyn, klicka *Välj zip-fil…* och peka ut temats zip-fil ("Installable WordPress files only" från ThemeForest). Appen frågar varje sajt vilka teman den har, markerar de som har ett äldre Enfold och skickar zip-filen till de du väljer, en i taget, via pluginet och inloggningsnyckeln. På sajten installerar WordPress temat med sin egen uppdateringsfunktion. Det gamla temat sparas som backup tills det nya har kontrollerats och återställs om något går fel. Appen stannar vid första felet. Pluginet tar bara emot temat `enfold` (ändras med filtret `kallet_login_theme_slugs`), kräver en signerad förfrågan som binder just den filen, och att användaren får installera teman. Gränsen för uppladdningens storlek sätts av webbhotellet (`post_max_size`). Sajter som stoppar den visas med ett felmeddelande och får tas för hand. Kräver plugin 0.7.0 på sajten, vilket sker automatiskt.

**Uppdatera pluginet direkt:** i *Uppdatera tema…* finns knappen *Uppdatera pluginet på sajterna*. Den ber varje sajt hämta senaste versionen av Kallet WP Login från GitHub direkt (signerad förfrågan, samma nyckel som inloggningen), i stället för att vänta på schemat. Kräver plugin 0.8.0 på sajten. Sajter med `KALLET_LOGIN_NO_AUTOUPDATE` svarar att de är avstängda. GitHub tillåter få anrop per timme från samma IP-adress, så på webbhotell med många sajter kan några behöva försökas igen senare.

**Claude på din Mac:** appen ser själv till att alla Claude-trådar som körs på din Mac når dina sajter. Den ber pluginet (0.10.0 eller senare) skapa ett extra programlösenord, "Claude Mac", åt `claude-assistant` på varje sajt, sparar det i `~/.kallet-wp-login/sites/` (bara läsbart för dig) och installerar kommandot `~/.local/bin/kallet-site` samt en kort instruktion i `~/.claude/CLAUDE.md`. Du behöver inte kopiera något. Det är fortfarande pluginet på sajten som släpper in eller nekar: när åtkomsten är avstängd i menyn nekas lösenordet. *Ta bort åtkomst* på en sajt tar också bort Mac-lösenordet och appen skapar inget nytt förrän du ställer in åtkomst igen. Lösenordet i molnet (det som skapas med *Ställ in åtkomst…*) påverkas inte.

**Claude-åtkomst:** *Claude-åtkomst…* i menyn styr vilka sajter Claude får arbeta med. *Ställ in åtkomst…* skapar på varje vald sajt användaren `claude-assistant` (administratör eller redaktör) med ett programlösenord, som visas en gång så att du kan lägga in det hos Claude. Åtkomsten är avstängd från början. *Slå på* släpper in Claude i 1, 4 eller 8 timmar eller tills vidare, och *Slå av* stänger den direkt. Det är pluginet på sajten som avgör: när åtkomsten är av eller har gått ut nekas inloggning med programlösenordet, så inget lösenord behöver bytas. *Visa vad Claude gjort* visar de senaste REST-anropen, och *Ta bort åtkomst* raderar användaren. Kolumnen *Hos Claude* och blå sajtnamn visar vilka sajter du har lagt in hos Claude. I huvudmenyn blir pricken lila medan Claude är påslagen på sajten (tooltipen visar till vilken tid), och blå för en sajt som fungerar och är inlagd hos Claude. Går något fel visas den vanliga färgen (orange eller röd) i stället. Appen kan inte se vad Claude har sparat, men pluginet rapporterar när programlösenordet senast användes, och då markeras sajten av sig själv. Du kan också sätta markeringen för hand med *Markera som inlagd hos Claude*. Den nollställs när du ställer in åtkomsten på nytt eller tar bort den, eftersom det gamla lösenordet då slutar gälla. Kräver plugin 0.9.0 och att WordPress tillåter programlösenord (5.6 eller nyare, https).

**Snabbval i menyn:** för en sajt som är inställd för Claude visar undermenyn *Slå på Claude i 4 timmar* eller, när åtkomsten är på, *Slå av Claude (på till …)*.

**Många sajter:** med fler än åtta sajter visas *Sök sajt…* (⌘F) i menyn. Skriv, tryck Retur och sajten öppnas.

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

## Elementor via Claude

Medan åtkomsten för Claude är påslagen kan Claude läsa och ändra en sidas Elementor-innehåll direkt (pluginet 0.11.0 eller nyare):

- `GET  /wp-json/kallet/v1/elementor/<sid-id>` läser sidans innehåll och en `hash`.
- `POST /wp-json/kallet/v1/elementor/<sid-id>` med `{data, base_hash}` sparar. Om sidan har ändrats sedan den lästes avvisas sparningen (409).
- `POST /wp-json/kallet/v1/elementor/<sid-id>/restore` återställer den senaste säkerhetskopian (eller en given `backup`-tid).

Före varje sparning sparas en säkerhetskopia (de åtta senaste behålls) och Elementors cache rensas. Funktionen går bara att använda som `claude-assistant` och bara när åtkomsten är på.
