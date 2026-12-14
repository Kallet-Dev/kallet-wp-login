# Instruktioner till Claude

## Arbeta på användarens WordPress-sajter

Användaren har många WordPress-sajter med pluginet Kallet WP Login. Det här gäller när hen ber dig läsa eller ändra något på en sajt, även i en ny session.

- **Åtkomst:** per sajt finns en WordPress-användare `claude-assistant` med ett programlösenord. Använd aldrig Kallet Login-nycklarna och be inte om dem.
- **Lösenorden finns redan.** De är sparade som nätverkshemligheter i miljön "WordPress-sajter" (`get_environment` listar dem under `network_secrets`, en post per sajt). Proxyn lägger på dem själv: anropa `https://<sajt>/wp-json/wp/v2/...` med `curl` utan egen `Authorization`-rubrik. Sessionen måste köra i miljön "WordPress-sajter" för att ha dem.
- **Prova först:** `curl -s "https://<sajt>/wp-json/wp/v2/users/me?context=edit"`.
  - `200` och `slug: claude-assistant` betyder att det fungerar.
  - `kallet_claude_off` eller `rest_not_logged_in` betyder att åtkomsten är avstängd eller har gått ut. Be användaren slå på den i Kallet-appen: menyraden → sajten → "Slå på Claude i 4 timmar" (eller "Claude-åtkomst…"). Fråga inte efter lösenord.
  - Ger `/wp-json/` 404, använd `?rest_route=/wp/v2/...`.
- **Saknas sajten bland nätverkshemligheterna:** be om lösenordet med `request_credential` (`host`, `suggested_type: basic`). Användaren kopierar användarnamn och lösenord från appens ruta "Claude-åtkomst" (Ställ in åtkomst…). Be aldrig användaren klistra in lösenord i chatten.
- **Arbetssätt:** läs först, ändra bara det användaren ber om, bekräfta innan något som är svårt att ångra (radera, publicera, ändra pris eller betalning), kontrollera resultatet efteråt och be användaren slå av åtkomsten när ni är klara.
- Spara aldrig lösenord i filer, commit-meddelanden eller svar.

## Om repot

Mac-appen (Swift, `app/`) och pluginet (`plugin/kallet-wp-login.php`) släpps tillsammans. En ändring på `main` med ny `VERSION` bygger och släpper automatiskt via GitHub Actions. Höj `VERSION`, pluginets `Version:`-rad och `const VERSION` tillsammans.
