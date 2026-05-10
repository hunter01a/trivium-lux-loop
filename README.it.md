# Trivium Lux Loop

**Un framework a quattro agenti file-based per Claude Code, che impara da sé stesso. Ora con orchestrazione autonoma in tmux.**

[🇬🇧 English](README.md) · 🇮🇹 Italiano

Tre agenti in un loop caldo, un demone a fianco, un pilota opzionale in tmux che fa girare tutto mentre dormi. Non chattano tra loro — passano messaggi attraverso file markdown. Il file system *è* il bus di comunicazione, il che significa che tutto è ispezionabile con `cat` e versionabile con `git`.

Tra agenti: chiavi strutturali in inglese + contenuto valoriale in cinese semplificato. Verso l'umano: prosa ricca e articolata in qualunque lingua tu stia chattando. La codifica cinese è un trucco di densità token — vedi [docs/compact-protocol.md](docs/compact-protocol.md).

---

## Il problema che risolve

Stai facendo girare sessioni di codice lunghe con Claude Code. Cinque modi di rompersi continuano a colpirti:

1. **Collasso del contesto** — l'agente sfora il budget a metà task e l'auto-compact cancella metà del lavoro.
2. **Bug nascosti** — la prima passata dichiara successo; la seconda trova che il keyword matcher era rotto al 72%.
3. **Bloccato in modalità debug** — dopo aver letto una wiki piena di "fix questo, fix quello", il contesto dell'agente è avvelenato di energia da bug-fixing. Si perde i miglioramenti ovvi che occhi freschi avrebbero visto.
4. **Stanchezza da babysitting** — orchestrare 8+ sessioni a mano, copiare-incollare prompt, controllare i pane per capire se hanno finito. Ore di attenzione umana per lavoro che dovrebbe girare da solo.
5. **Gonfiore delle regole** — il tuo `CLAUDE.md` cresce da 80 righe a 800, e metà descrive bug fixati mesi fa che nessuno ha mai ritirato.

Trivium Lux Loop affronta tutti e cinque con un workflow testato sul campo per ~300 sessioni Claude Code su due codebase reali in produzione. Vedi [examples/case-study-zbuy.md](examples/case-study-zbuy.md) (modalità manuale, marketplace, ~6 mesi) e [examples/case-study-luxlab-v2.md](examples/case-study-luxlab-v2.md) (modalità autonoma, rewrite FastAPI, maggio 2026).

---

## A chi serve

Questo framework è opinionato. Non è per tutti. Sii onesto con te stesso prima di adottarlo.

### Buon match

- **Sviluppatore solo con un progetto serio.** Hai una codebase in produzione, vuoi la qualità di un team da cinque persone senza assumere quattro persone.
- **Founder non tecnico che orchestra Claude Code.** Sai cosa vuoi spedire. Non scrivi codice tu. Il framework ti permette di delegare la scrittura mantenendo il controllo qualità + scope. (Questo è il caso studio LuxLab.)
- **Team che gestisce una migrazione critica o un rewrite.** Vuoi correttezza più che velocità. I bug presi in passata 2 costano meno dei bug presi in produzione.
- **Progetto con un backlog definito.** Dieci sessioni o più, pianificate in anticipo. Sotto le cinque sessioni l'overhead di orchestrazione non vale.

### Match sbagliato

- **Script una tantum o file singoli.** Usa direttamente claude.ai chat — il framework è più pesante del task.
- **Esperimenti veloci, codice hobby.** Nessun ritorno per il setup.
- **Budget API zero.** Claude Pro a $20/mese è il pavimento; sotto, usa il free tier senza questo.
- **Non sei disposto a leggere un `RPT-*.md` prima di mergeare.** Il valore del framework viene dal rivedere il lavoro degli agenti. Se mergi alla cieca, salta questo.

---

## Realtà dei costi

Piani e cosa sbloccano:

| Piano | $/mese | Caso d'uso |
|-------|--------|-----------|
| **Pro** | $20 | Modalità manuale, sessioni piccole, progetto singolo |
| **Max 5x** | $100 | Singolo dev, modalità manuale, progetto serio |
| **Max 20x** | $200 | Modalità autonoma di notte, multi-progetto, sweet spot |
| **API pay-per-token** | variabile | Necessario per auto-split del Pilot e per il Classifier (anche se hai un piano Max) |

Numeri reali dal rewrite LuxLab v2 (FastAPI + SQLAlchemy 2.0 async, maggio 2026):

- **13 sessioni triple-pass su Max 20x:** circa 5-7 giorni di lavoro reale, nessun costo API in più.
- **Stesso carico su API pay-per-token (Sonnet 4.6 stimato):** circa €50-70.
- **Modalità autonoma con il Classifier v0.3:** +€2-5 a sessione autonoma per le chiamate API del classifier (overhead piccolo, gain di affidabilità grande).
- **Auto-split block-mode via Anthropic API:** circa €0.20-0.50 a split (Sonnet 4.6).

Triple pass costa circa **1.5×** i token di una singola passata. La terza passata su contesto fresco è solitamente breve — è uno scan di rifinitura, non un'implementazione completa. Su un piano flat (Pro/Max/Team) il costo extra è zero in dollari; spendi un po' del budget settimanale.

**Se il tuo progetto è critico, lo scambio vale. Se è esplorativo, fai single-pass e salta il framework.**

---

## Architettura in un'immagine

```
    ┌───────────┐       ┌───────────┐       ┌───────────┐
    │ Architect │       │ Executor  │       │  Auditor  │
    │   pianifica│      │   codifica │      │   verifica│
    └─────┬─────┘       └─────┬─────┘       └─────┬─────┘
          │                   │                   │
          ▼                   ▼                   ▼
    ┌─────────────────────────────────────────────────┐
    │              BUS FILE SYSTEM                    │
    │  CLAUDE.md  │   docs/*.md   │   RPT-*.md        │
    │  (regole)   │  (coda task)  │  (report)         │
    └─────────────────────────────────────────────────┘
                          ▲
                          │   si attiva quando CLAUDE.md > soglia
                          │
                    ┌───────────┐
                    │  Curator  │  (demone, off-loop)
                    │  pota     │
                    └───────────┘
                          ▲
                          │   opzionale: orchestra gli agenti sopra
                          │   in tmux, autonomamente
                          │
                    ┌───────────┐
                    │   Pilot   │  (modalità autonoma, v0.3+)
                    │  guarda   │  + Classifier (sperimentale)
                    └───────────┘
```

Vedi [AGENTS.md](AGENTS.md) per le definizioni complete dei ruoli e [docs/autonomous-mode.md](docs/autonomous-mode.md) per il Pilot.

---

## Due modi per usarlo

**Modalità manuale** (v0.1+) — leggi i prompt, li incolli in Claude Code, torni dopo ogni sessione. Massimo controllo, massimo coinvolgimento. Migliore per lavoro ad alto rischio dove vuoi validare ogni step.

**Modalità autonoma** (v0.3+, accesso anticipato) — uno script `pilot.sh` orchestra Claude Code in tmux, fa girare le sessioni una dopo l'altra, sorveglia il budget di contesto, splitta sessioni al volo se sforano la soglia, rileva il completamento via file flag. La lanci prima di andare a dormire; ti svegli con una pila di report. Migliore per progetti con backlog chiaro di sessioni ben specificate.

Entrambe le modalità usano gli stessi quattro agenti e lo stesso bus file-based. Puoi alternare progetto per progetto, task per task, persino a metà task.

---

## Le tre regole che fanno la differenza

Empiricamente, tre regole valgono ~90% del guadagno qualitativo:

1. **Fermati al 50% di contesto** (40% su Opus — brucia token più velocemente). Scrivi il report di sessione *prima* di fermarti, mai dopo. Vedi [docs/context-budget.md](docs/context-budget.md).
2. **Tripla passata, non doppia** (aggiornamento v0.3 — vedi sotto). L'Auditor non è opzionale, e il Refiner è quello che cattura ciò che il bug-tunnel dell'Auditor ha mancato.
3. **Task prima, bonus dopo.** Completa il lavoro richiesto *prima* di scrutinare il codice adiacente non documentato. Mai lasciare che le scoperte bonus affamino il task primario. Vedi [prompts/executor.md](prompts/executor.md).

Tutto il resto in questo repo supporta queste tre regole.

---

## Tripla passata — cosa è cambiato in v0.3

v0.1–v0.2 facevano **doppia passata**: P1 implementa (Executor), P2 verifica (Auditor). Funziona, ma ha una debolezza nota: l'Auditor legge gli stessi MD di problemi che l'Executor legge, quindi il suo modello mentale è viziato dallo stesso set di bug noti. Cattura quello che P1 ha mancato *dentro quella cornice*. Raramente cattura raffinamenti *fuori* da quella cornice.

v0.3 introduce una terza passata:

- **P1 — Implementa.** Contesto pieno: SESSION + HINT + CLAUDE.md + MD di problemi rilevanti. L'Executor codifica.
- **P2 — Verifica.** Contesto pieno: come P1, più il git diff di P1 e i suoi report. L'Auditor lancia smoke test, controlla ogni bullet del DoD, fallisce in fretta sui regressi.
- **P3 — Raffina** *(nuovo)*. Contesto fresco: solo lo spec della SESSION + la codebase post-P2. **Niente MD di problemi, niente storia bug, niente ingombro `CLAUDE.md`.** Un Executor fresco legge lo spec e il codice funzionante e si chiede: "dato che questo è ora fatto, cosa migliorerei?" Trova: codice morto, edge case mancanti, naming, performance, gap nei commenti, opportunità di refactor. Opzionale, veloce, spesso cattura cose che P1 e P2 hanno mancato perché erano troppo vicine ai bug.

P3 **non** è un'altra passata di debug. È una passata di rifinitura eseguita da un agente che non sa cosa è stato difficile. Falla sulle sessioni core; saltala su quelle banali. Vedi [docs/triple-pass.md](docs/triple-pass.md).

---

## Casi studio

- **[ZBUY marketplace](examples/case-study-zbuy.md)** — marketplace italiano B2B di moda, ~6 mesi di sessioni in modalità manuale, ~300 esecuzioni Claude Code, la codebase dove il framework è stato formalizzato per la prima volta.
- **[LuxLab v2 rewrite](examples/case-study-luxlab-v2.md)** — rewrite FastAPI + SQLAlchemy 2.0 async di un backend Flask, maggio 2026, primo progetto eseguito end-to-end in modalità autonoma. Include le storie dei bug dietro la rilevazione completion via file-flag e la verifica anti-deployment-drift — entrambi fallimenti veri, entrambi hanno plasmato il design.

Entrambi i casi studio riportano numeri concreti: token consumati, dollari spesi, sessioni splittate, bug presi per passata, tempo orologio reale, cosa è fallito e come è stato fixato.

---

## Stato

**v0.3 — release candidate.**

| Feature | Stato |
|---------|-------|
| Tripla passata | Pronta produzione |
| Block mode (manuale + auto-split) | Pronta produzione |
| Curator self-pruning | Pronta produzione |
| Modalità autonoma (Pilot + Watcher + file-flag detection) | Accesso anticipato — un progetto end-to-end al momento della scrittura |
| Classifier agent (Livello 1 self-healing: retry / fix-env / halt-notify) | Sperimentale — disabilitato per default, opt-in con `--enable-classifier` |
| Auto-fix agent (Livello 2 self-healing: env fix + retry) | Roadmap v0.4 |
| Re-architect agent (Livello 3 self-healing: riscrive le SESSION specs) | Roadmap v0.4, ricerca |

PR benvenute, specialmente per:

- Script Curator di verifica per linguaggi specifici (Python, Go, Rust, TS)
- Integrazione con CI così l'Auditor gira automaticamente sulle PR
- Metriche di scoring (rapporto tra bug presi in P1 vs P2 vs P3 come segnale di maturità progetto)
- Supporto Windows per il Pilot (al momento solo Linux/macOS — dipendenza tmux)

---

## Sponsor

Costruito da **[Lux Lab S.r.l.](https://luxlab.it)** — la società dietro il marketplace ZBUY e questa metodologia. Se Trivium Lux Loop ha fatto risparmiare ore al tuo team, dai un'occhiata a cosa Lux Lab sta costruendo.

---

## Licenza

MIT. Vedi [LICENSE](LICENSE).
