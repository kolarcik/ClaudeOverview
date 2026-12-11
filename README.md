<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Ikona aplikace Claude Overview">
</p>

<h1 align="center">Claude Overview</h1>

<p align="center">
  Aplikace pro macOS, která přehledně ukazuje rozdělané projekty a sessions v Claude Code:<br>
  v jakém jsou stavu, co na tebe čeká a jak daleko je práce v gitu.
</p>

<p align="center">
  <a href="https://github.com/kolarcik/ClaudeOverview/releases/latest">Stáhnout poslední verzi (DMG)</a>
</p>

## Náhledy

Snímky jsou z ukázkového režimu s vymyšlenými projekty (`--demo`).

**Přehled:** co právě běží nebo na tebe čeká, karty projektů se stavem a důvodem, časová osa sessions.

![Přehled projektů](docs/screenshots/overview.png)

**Dashboard:** projekty rozřazené do sloupců jako v kanbanu.

![Dashboard](docs/screenshots/dashboard.png)

**Detail projektu:** kde jsi skončil, instrukce a agenti, sessions a stav gitu.

![Detail projektu](docs/screenshots/detail.png)

## Co umí

- **Přehled projektů** s kartami: stav, větev, fáze práce (Rozpracováno → Commit → Push → V main), důvod stavu a poslední session.
- **Stavy sessions**: čeká na povolení, ptá se tě, pracuje, tvůj tah, otevřená. S hooks jsou přesné a mění se okamžitě.
- **Časová osa** sessions za posledních 14 dní.
- **Dashboard** jako kanban: projekty přetahuješ mezi sloupci, které si můžeš přidat, přejmenovat (dvojklikem), posunout i smazat. Rozřazení se ukládá do `~/.claude-overview/board.json`, nové projekty padají do sloupce Nezařazené.
- **Detail projektu**: kde jsi skončil (poslední prompt a odpověď), seznam sessions, necommitnuté soubory.
- **Instrukce a agenti**: CLAUDE.md, AGENTS.md (i vnořené), `.claude/agents`, `commands`, `skills`, `rules`, Copilot instrukce, README a paměť Claude Code. Kliknutím se otevřou naformátované v samostatném okně (s přepnutím na zdroj). Globální instrukce z `~/.claude` mají vlastní položku v postranním panelu.
- **Otevření session v aplikaci Claude** (nebo pokračování v Terminálu).
- **Ikona v řádku nabídek** s počtem sessions, které na tebe čekají. Dá se vypnout v Nastavení.
- Projekty z postranního panelu aplikace Claude mají přednost před složkou.
- Části jedné session aplikace Claude (po přesunu do jiné složky nebo převinutí) se slučují do jedné session.
- **Archivované sessions** (v aplikaci Claude) a projekty jen s archivovanými sessions jsou skryté; zapneš je v Nastavení. Projekty jde i ručně skrýt (pravým tlačítkem) a v Nastavení zase vrátit.
- **Vzhled:** podle systému, světlý, nebo tmavý (Nastavení → Vzhled).
- **Úvodní průvodce** při prvním spuštění nabídne instalaci hooks a ikonu v řádku nabídek. Obojí jde později změnit v Nastavení.

## Sestavení

Stačí Command Line Tools (Xcode není potřeba), macOS 14 nebo novější.

```bash
./make-app.sh
open ClaudeOverview.app
```

`make-app.sh` sestaví release, složí ikonu z `Resources/icon-1024.png` a zabalí vše do `ClaudeOverview.app`.

DMG pro release (vznikne v `dist/`):

```bash
./make-dmg.sh
```

Podepisování je stejné jako u MacMetrix: aplikace se podepíše certifikátem **Developer ID Application** (tým 3ZN9TSG9S7) s hardened runtime a časovým razítkem, DMG se podepíše, notarizuje u Apple a lístek se k němu sešije (`stapler`). Potřebuješ k tomu:

1. certifikát Developer ID Application v klíčence (skript ho najde sám, případně ho zadej v `SIGN_IDENTITY`),
2. profil pro notarizaci v klíčence (jednou):

```bash
xcrun notarytool store-credentials notary --apple-id <tvé Apple ID> --team-id 3ZN9TSG9S7
```

Bez certifikátu se aplikace podepíše jen lokálně (ad-hoc) a na jiném Macu ji Gatekeeper zablokuje. Bez profilu je DMG podepsané, ale ne notarizované. Skript v obou případech vypíše varování.

Protože Command Line Tools neobsahují makra SwiftUI, kód nepoužívá `@State` ani `@Observable`. Stav drží `Store` (`ObservableObject`) a nastavení `@AppStorage`.

## Hooks pro přesný stav

Bez hooks se stav sessions jen odhaduje. Nejjednodušší je nainstalovat je z aplikace (úvodní průvodce nebo Nastavení → Hooks). Instalace přidá do `~/.claude/settings.json` hooks pro události SessionStart, UserPromptSubmit, PostToolUse, PermissionRequest, Notification, Stop a SessionEnd:

```bash
python3 hooks/install.py
```

Skript hooku se zkopíruje do `~/.claude-overview/hook.sh` a zapisuje do `~/.claude-overview/events.log`. U událostí nástrojů ukládá jen ID session. Před změnou se uloží záloha `settings.json`. Odebrání:

```bash
python3 ~/.claude-overview/install.py --uninstall
```

## Odkud bere data

Vše jen lokálně, nic se neodesílá:

| Zdroj | Co z něj čte |
|---|---|
| `~/.claude/projects/*/*.jsonl` | přepisy sessions (jen začátek a konec souboru) |
| `~/.claude/sessions/*.json` | běžící sessions |
| `~/.claude-overview/events.log` | události z hooks |
| `~/Library/Application Support/Claude/claude-code-sessions/` | sessions aplikace Claude a jejich ID |
| `~/Library/Application Support/Claude/claude_desktop_config.json` | projekty z postranního panelu aplikace Claude |
| `git` v každém projektu | větev, změny, nepushnuté commity |

Formáty těchto souborů jsou interní a nedokumentované, takže je nová verze Claude Code nebo aplikace Claude může změnit. Stejně tak odkazy `claude://code/continue?session=local_…` a `claude://resume?session=<id>`.

## Ladicí volby

```bash
.build/release/ClaudeOverview --dump                     # výpis načtených projektů a stavů
.build/release/ClaudeOverview --render-menubar out.png   # obsah menu baru jako obrázek
echo "Mám pokračovat?" | .build/release/ClaudeOverview --check-question
ClaudeOverview.app/Contents/MacOS/ClaudeOverview --install-hooks     # instalace hooks (i --uninstall-hooks)
open ClaudeOverview.app --args --onboarding              # otevře úvodního průvodce
open ClaudeOverview.app --args --demo                    # ukázkový režim s vymyšlenými projekty (pro snímky)
open ClaudeOverview.app --args --window-size 1440x900    # velikost hlavního okna
open ClaudeOverview.app --args --project Homeki          # otevře rovnou detail projektu
open ClaudeOverview.app --args --board                   # otevře rovnou Dashboard
open ClaudeOverview.app --args --open-instruction "$PWD/README.md"   # náhled Markdownu
open ClaudeOverview.app --args --about                   # otevře okno O aplikaci
open ClaudeOverview.app --args --settings                # otevře Nastavení
```

## Ikona

Ikonu vykresluje `design/make-icon.swift`:

```bash
swift design/make-icon.swift Resources/icon-1024.png
```

© 2026 Luděk Kolarčík
