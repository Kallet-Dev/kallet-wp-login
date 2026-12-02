# Kallet WP Login

Menyradsapp för macOS: välj en WordPress-sajt i menyn och bli inloggad i wp-admin med ett klick.

## Hur det fungerar

Varje sajt har ett litet tillägg (`plugin/kallet-wp-login.php`) och en egen hemlig nyckel. När du väljer en sajt skapar appen en länk som är signerad med nyckeln (HMAC-SHA256) och öppnar den i webbläsaren. Pluginet kontrollerar signaturen och loggar in användaren.

- Länken gäller i 60 sekunder och kan bara användas en gång.
- Nycklarna ligger i en fil som bara ditt användarkonto kan läsa (`~/Library/Application Support/KalletWPLogin/secrets.json`, rättigheter 0600), så macOS frågar aldrig om lösenord, även om appen byggs om. Nycklar som sparats i nyckelringen av en äldre version flyttas dit automatiskt. Inga inloggningslösenord sparas.
- Fungerar med 2FA, eftersom länken går förbi inloggningssidan.
- Kräver HTTPS på sajten. Efter 10 felaktiga försök från samma IP blockeras den i 5 minuter.
- Nyckeln gäller en sajt åt gången. Den som har den kan logga in som valfri användare på just den sajten, så behandla den som ett lösenord.

## Installera pluginet på en sajt

1. Kopiera `plugin/kallet-wp-login.php` till `wp-content/mu-plugins/` (eller ladda upp som vanligt tillägg).
2. Gå till **Verktyg → Kallet WP Login** och kopiera rutan med konfiguration.
3. Valfritt: sätt `define( 'KALLET_LOGIN_SECRET', '...minst 32 tecken...' );` i wp-config.php så hamnar nyckeln inte i databasen.

## Bygg appen

```sh
scripts/build-app.sh
```

Skapar `build/Kallet WP Login.app`. Gränssnittet är skrivet med AppKit, så det räcker med Command Line Tools (ingen Xcode). Flytta den till Program och starta den. Första gången: högerklicka → Öppna, eftersom appen inte är notariserad.

Lägg till sajter via **Hantera sajter…** i menyn, antingen med knappen *Klistra in från urklipp* eller för hand. Under Webbläsare kan du välja vilken webbläsare länkarna ska öppnas i.

## iPhone

`web/kallet-login.html` är en webbapp med samma funktion för iPhone. I Mac-appen: Hantera sajter → Kopiera alla. Klistra in i webbappen (Handoff delar urklippet mellan Mac och iPhone).

## Statusprickar

I Mac-appens meny visar en grön eller röd prick om sajten går att logga in på. Appen frågar pluginet (`?kallet_check=1`, kräver plugin 0.2.0 eller senare) om pluginet, nyckeln och användaren stämmer, utan att logga in. Rött visar orsaken när du håller muspekaren över namnet. iPhone-webbappen kan inte göra kontrollen eftersom sidan inte får anropa andra adresser.

## Tester

```sh
php tests/verify.php          # pluginets signaturkontroll
php tests/check_mode.php ok   # kontrolläget (ok, badkey, nouser, nocheck)
cd app && swift test          # appens länkbygge, samma testvektor
```

Båda testen använder samma signaturvektor, så appen och pluginet kan inte glida isär utan att något går sönder.
