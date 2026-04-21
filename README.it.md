# Trivium Lux Loop

**Un framework a quattro agenti, basato su file, per Claude Code — che impara da se stesso.**

[🇬🇧 English](README.md) · 🇮🇹 Italiano

Tre agenti in un loop attivo, un daemon di manutenzione di lato. Non dialogano — si scambiano messaggi attraverso file markdown. Il file system *è* il message bus, quindi tutto è ispezionabile con `cat` e versionabile con `git`.

Tra agenti: keys strutturali in inglese + contenuto in cinese semplificato. Verso l'umano: prosa articolata e ricca, nella lingua in cui stai chattando. L'encoding cinese è un trucco di densità token — vedi [docs/compact-protocol.md](docs/compact-protocol.md).

---

## Il problema che risolve

Stai facendo sessioni lunghe con Claude Code. Tre modalità di fallimento si ripetono:

1. **Collasso del contesto** — l'agente sfora il budget a metà task e l'auto-compact cancella metà del lavoro.
2. **Bug nascosti** — la prima passata dichiara successo; la seconda scopre che il keyword matcher era rotto al 72%.
3. **Rule bloat** — il tuo `CLAUDE.md` cresce da 80 righe a 800, e la metà descrive bug fixati mesi fa ma mai ritirati.

Trivium Lux Loop affronta tutti e tre con un workflow testato su ~300 sessioni Claude Code reali su un marketplace in produzione (vedi [examples/case-study.md](examples/case-study.md)).

---

## Architettura in una figura

```
   ┌───────────┐       ┌───────────┐       ┌───────────┐
   │ Architect │       │ Executor  │       │  Auditor  │
   │   pianif. │       │   codice  │       │  verifica │
   └─────┬─────┘       └─────┬─────┘       └─────┬─────┘
         │                   │                   │
         ▼                   ▼                   ▼
   ┌─────────────────────────────────────────────────┐
   │              FILE SYSTEM BUS                    │
   │  CLAUDE.md  │   docs/*.md   │   RPT-*.md        │
   │  (regole)   │  (coda task)  │  (report)         │
   └─────────────────────────────────────────────────┘
                         ▲
                         │   si attiva quando CLAUDE.md > soglia
                         │
                   ┌───────────┐
                   │  Curator  │  (daemon, fuori loop)
                   │  pota     │
                   └───────────┘
```

Per i dettagli completi sui ruoli vedi [AGENTS.md](AGENTS.md).

---

## Quickstart

**Prerequisiti:** Claude Code installato (`npm i -g @anthropic-ai/claude-code`), un progetto con cartella `docs/`, `bash`.

```bash
# 1. Copia nel tuo progetto
cp -r trivium-lux-loop/rules/CLAUDE.md.template /path/al/tuo/progetto/CLAUDE.md
cp -r trivium-lux-loop/scripts/ /path/al/tuo/progetto/scripts/
mkdir -p /path/al/tuo/progetto/docs

# 2. Personalizza CLAUDE.md con il contesto del tuo progetto
$EDITOR /path/al/tuo/progetto/CLAUDE.md

# 3. Crea il primo task (sessione Architect in claude.ai produce il file TASK)
./scripts/new-task.sh fix-auth-jwt

# 4. Incolla il prompt generato in Claude Code (Sonnet)
claude --dangerously-skip-permissions

# 5. Dopo la sessione Executor, lancia l'Auditor
./scripts/start-audit.sh fix-auth-jwt

# 6. Periodicamente, quando CLAUDE.md supera la soglia
./scripts/run-curator.sh
```

---

## I quattro agenti

| Agente | Modello (suggerito) | Quando | Scrive |
|--------|---------------------|--------|--------|
| **Architect** | Opus (chat) | Fase di planning | `docs/TASK-*.md` |
| **Executor** | Sonnet (Claude Code) | Ogni sessione di lavoro | `RPT-*.md` |
| **Auditor** | Opus 4.x (Claude Code) | Dopo ogni Executor | `RPT-*-VERIFY.md` |
| **Curator** | Sonnet (Claude Code) | Quando `CLAUDE.md` > N righe | `CLAUDE.md` aggiornato + `retired-rules.md` |

Dettagli completi in [AGENTS.md](AGENTS.md).

---

## Block mode — per TASK file troppo lunghi per una singola sessione

Quando un TASK file supera ~250 righe, una singola sessione Executor non riesce a leggerlo, fare il lavoro e scrivere il report dentro il budget di contesto. Il block mode risolve spezzando il TASK in blocchi auto-sufficienti, ognuno eseguito in una **sessione fresca** con solo il verify report del blocco precedente come contesto da riportarsi dietro.

```bash
# Split automatico via API Anthropic (richiede ANTHROPIC_API_KEY)
./scripts/split-task.sh il-mio-task-lungo

# Poi alterna Executor/Auditor su ogni blocco; next.sh capisce da solo
./scripts/next.sh il-mio-task-lungo   # stampa il prossimo prompt
# (incolla in Claude Code, lavora, torna)
./scripts/next.sh il-mio-task-lungo   # stampa il prossimo prompt (ora per Auditor)
# ... continua finché tutti i blocchi sono fatti ...

# Consolida
./scripts/finalize.sh il-mio-task-lungo
```

TASK corti (sotto le 250 righe) girano in single-session mode — niente split, niente overhead. Vedi [docs/block-mode.md](docs/block-mode.md) per il design completo.

---

## Perché funziona quando gli altri framework non funzionano

La maggior parte dei framework agentici tiene lo stato in RAM o in database. Funziona finché qualcosa non crasha o il contesto si riempie — a quel punto perdi il filo. Trivium Lux Loop non tiene mai stato al di fuori del file system, quindi:

- Puoi **fermarti e riprendere** qualsiasi sessione su qualsiasi macchina in qualsiasi momento.
- **Git** è il tuo audit log — ogni contributo di ogni agente è un commit.
- **Nessun orchestratore** da configurare; `bash` + `cat` è il runtime.
- **Il file delle regole si pota da solo** tramite il Curator, quindi la conoscenza non si ossifica in bloat.
- **I messaggi tra agenti usano keys inglesi + valori in cinese** (vedi [compact-protocol.md](docs/compact-protocol.md)) — 15-30% di risparmio token sui file intermedi densi di prosa, oltre al risparmio della notazione strutturata. L'output verso l'umano resta sempre in prosa ricca. **Nota:** il risparmio token conta soprattutto per chi usa le API pagando a token. Sui piani flat (Claude Pro/Max/Team) il risparmio diretto in euro è zero, ma guadagni comunque headroom di contesto per sessione — meno token bruciati sui file intermedi significano più spazio per il lavoro vero prima che parta l'auto-compact. Opzionale per chi ha abbonamento flat, consigliato per chi usa API.

Gli ultimi due punti sono quelli che gli altri framework non affrontano. Leggi [docs/curator-protocol.md](docs/curator-protocol.md) e [docs/compact-protocol.md](docs/compact-protocol.md) per il design.

---

## Le tre regole che fanno la differenza

Empiricamente, tre regole contano per ~90% del guadagno di qualità:

1. **Stop al 50% di contesto** (40% su Opus — brucia token più in fretta). Scrivi il report di sessione *prima* di fermarti, mai dopo. Vedi [docs/context-budget.md](docs/context-budget.md).
2. **Doppia passata su tutto.** L'Auditor non è opzionale. Il lavoro di prima passata *sembra* fatto; il lavoro di seconda passata *è* fatto. Vedi [docs/why-double-pass.md](docs/why-double-pass.md).
3. **Prima il task, poi il bonus.** Completa il lavoro richiesto *prima* di ispezionare codice adiacente non documentato. Mai far morire il task primario per inseguire bonus. Vedi [prompts/executor.md](prompts/executor.md).

Tutto il resto in questo repo serve a supportare queste tre regole.

---

## Stato

v0.1 — testato in produzione su un singolo codebase reale, pubblicato per feedback. PR benvenute, specialmente per:

- Script di verifica del Curator per linguaggi specifici (Python, Go, Rust, TS)
- Integrazione CI per lanciare l'Auditor automaticamente sulle PR
- Metriche di scoring (rapporto bug trovati pass-1 vs pass-2 come segnale di maturità del progetto)

---

## Sponsor

Costruito da **[Lux Lab S.r.l.](https://luxlab.it)** — la società dietro al marketplace ZBUY e a questa metodologia. Se Trivium Lux Loop ti ha fatto risparmiare ore, dai un'occhiata a quello che sta costruendo Lux Lab.

---

## Licenza

MIT. Vedi [LICENSE](LICENSE).
