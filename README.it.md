# Claude Code Cockpit

[English](README.md). Questo è il testo italiano di notifiche e barra di stato; il metodo e gli strumenti in `tools/` sono descritti solo nel README inglese.

**Notifiche che ti riportano alla finestra giusta, e una barra di stato che dice quanto credito ti resta davvero.**

Se tieni aperte più sessioni di Claude Code in terminali diversi, due cose ti mancano di sicuro: accorgerti che una ti sta aspettando, e sapere quanto puoi ancora lavorare prima di sbattere contro i limiti del piano.

Questo risolve entrambe.

---

## Le notifiche

Quando una sessione ti fa una domanda o finisce un lavoro, arriva una notifica macOS che dice **quale progetto** e **cosa vuole**.

La parte che cambia la giornata: **cliccandola, il Mac ti porta esattamente sulla scheda del terminale di quella sessione.** Non su una finestra a caso — su quella giusta, ritrovata dal `tty`. Con dieci terminali aperti la differenza è fra ritrovare una sessione in un secondo e cercarla per un minuto.

Dettagli che sembrano piccoli e non lo sono:

- **Promemoria ripetuto**: se una domanda resta senza risposta, la notifica torna. Smette da sola appena rispondi o clicchi.
- **Si spegne quando torni**: appena scrivi qualcosa o Claude riprende a lavorare, i promemoria si annullano (`dismiss-notify.sh`). Niente notifiche per cose già risolte.
- **Niente doppioni**: c'è un tempo di raffreddamento, e le notifiche fantasma subito dopo uno stop sono filtrate.
- **Terminal.app**: il click seleziona la scheda giusta. **iTerm**: oggi porta solo in primo piano l'applicazione, senza scegliere la scheda.

## La barra di stato

```
🤖 Opus 5 (1M) │ 📁 my-project ⎇ master │ ⏱ 2h22m │ $5.18
▰▱▱▱▱▱▱▱▱▱ 12% ctx (125k/1.00M)
🕐 ▰▰▰▰▱▱▱▱▱▱ 41% 5h reset 19m │ 📅 ▰▰▰▰▰▰▰▰▱▱ 83% 7g reset 1g17h
✅ Anthropic operativo — eventuali errori sono lato tuo
```

Quello che conta: **i limiti veri del piano**, letti dall'account, non stimati. Quanto hai consumato della finestra di 5 ore e di quella settimanale, e quanto manca al reset di entrambe. Più il contesto della sessione, il modello, il progetto, il ramo git, durata e costo.

L'ultima riga interroga `status.claude.com`: quando qualcosa non va, ti dice subito se il problema è tuo o loro. È la riga che ti risparmia mezz'ora di debug su un guasto che non è tuo.

## Installazione

```bash
git clone https://github.com/GPRizzi/claude-code-cockpit.git
cd claude-code-cockpit
./install.sh
```

Serve `jq` e `python3`. Consigliato `brew install terminal-notifier`: senza, **hai solo i suoni**: nessuna notifica e nessun salto alla finestra giusta.

L'installer **non ti cancella niente**: fa un backup di `settings.json`, mette da parte i tuoi hook con lo stesso nome, e aggiunge i propri senza rimuovere quelli che hai già.

Poi **riavvia le sessioni aperte**: hook e statusline si leggono all'avvio, quindi una sessione già in corso non li vedrà.

### L'icona nelle notifiche

Metti un PNG quadrato in `~/.claude/assets/claude-icon.png` e comparirà dentro la notifica.

Non ne trovi uno nel repository di proposito: un'immagine di marca altrui non si ridistribuisce in un progetto di terzi. Metti quella che preferisci — funziona benissimo anche senza.

## Come legge i limiti

`bin/fetch-usage.sh` interroga `https://api.anthropic.com/api/oauth/usage` con il token OAuth che Claude Code tiene già nel Portachiavi. Nessun browser, nessuna credenziale in più: legge i tuoi dati con le tue credenziali, in locale.

⚠️ **Quell'endpoint non è documentato pubblicamente.** Funziona oggi, può cambiare senza preavviso. Se un giorno smette, la barra mostra il resto e segnala il dato mancante invece di rompersi.

Lo script è scritto per convivere con più sessioni aperte contemporaneamente:

- **lock atomico** — una sola sessione per volta interroga l'API, non tutte insieme
- **cache a 30 secondi** — la barra si aggiorna spesso, l'API no
- **backoff** — dopo un 429 aspetta 5 minuti prima di riprovare
- **stale-serve** — su un errore continua a mostrare l'ultimo valore buono fino a un'ora dall'ultima lettura riuscita, sempre con «· API» e **senza nessun avviso**: in quell'ora il dato può essere vecchio. Solo dopo compare l'errore

## Cosa viene installato

| File | Cosa fa |
|---|---|
| `hooks/notify-question.sh` | notifica quando una sessione ti chiede qualcosa, con promemoria ripetuto |
| `hooks/notify-stop.sh` | notifica quando una sessione finisce |
| `hooks/notify-subagent.sh` | suono alla fine di un subagent |
| `hooks/dismiss-notify.sh` | annulla i promemoria appena torni operativo |
| `hooks/focus-terminal.sh` | al click, porta in primo piano la scheda giusta |
| `statusline.sh` | la barra |
| `bin/fetch-usage.sh` | legge i limiti del piano |

## Disinstallare

```bash
rm ~/.claude/hooks/{notify-question,notify-stop,notify-subagent,dismiss-notify,focus-terminal}.sh
rm ~/.claude/statusline.sh ~/.claude/bin/fetch-usage.sh
```

e togli le voci corrispondenti da `~/.claude/settings.json` — oppure ripristina il backup che l'installer ha lasciato lì accanto.

## Licenza

MIT.
