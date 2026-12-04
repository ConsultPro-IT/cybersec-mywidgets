# Schnittstellen der Widgets

Alle Widgets holen ihre Daten per `GET` als JSON, ohne Anmeldung, aus dem lokalen Netz. Adressen und Ports stehen in
`konfiguration.local` (Hosts) und im Quelltext der Widgets (Ports und Pfade).

## Quellen aus dem Schwesterprojekt

Diese Quellen liefert [`cybersec-lagebild`](https://github.com/ConsultPro-IT/cybersec-lagebild) (Dashboard und Lagebild); sie sind dort beschrieben:

| Widget | Adresse |
|---|---|
| Infrastruktur-Puls | `<NAS>:7070/ops.json`, `<NAS>:7070/status.json` (Dashboard) |
| Netz und Internet | `<NAS>:7072/` (Speedtest), `<NAS>:7073/api/network` (Lagebild), `<NAS>:7070/wlan.json` (Dashboard) |

Handelsübliche Dienste: Prometheus (`<NAS>:9090/api/v1/alerts` und `/api/v1/query`), LM Studio (`/api/v0/models`), vLLM
(`/v1/models`, `/metrics`), Open-Meteo, Brightsky (DWD-Warnungen).

## Eigene Quellen, die hier beschrieben sein müssen

Zwei Quellen gibt es nicht im Schwesterprojekt. Wer die Widgets „Lage-Ampel“ und „Morgenbriefing“ nutzen will, stellt sie mit einem
beliebigen kleinen Dienst bereit. Alle Felder unten werden gelesen; fehlt eines, zeigt das Widget die Lücke statt abzustürzen.

### Lage-Ampel: `GET <NAS>:7076/api/lage` (Port in `Widgets/LageAmpel.swift`)

```json
{
  "ok": true,
  "ts": 1796373175.19,
  "stale": false,
  "stufe": "warn",
  "titel": "Updates und eine Sicherung brauchen Aufmerksamkeit",
  "text": "Zwei Server haben ausstehende Sicherheitsupdates. Die nächtliche Datenbanksicherung fehlt seit sechs Tagen.",
  "counts": { "ok": 212, "hint": 9, "warn": 4, "crit": 0 },
  "total": 225,
  "ok_pct": 94,
  "attention": [
    { "titel": "Veraltete Pakete auf Server A und B", "warum": "41 Updates ausstehend, davon 38 sicherheitsrelevant", "stufe": "warn" },
    { "titel": "Datenbanksicherung überfällig", "warum": "Die tägliche Vollsicherung fehlt oder ist zu alt.", "stufe": "warn" }
  ]
}
```

- `stufe` und `attention[].stufe`: `ok`, `hint`, `warn` oder `crit`.
- `ts`: Unix-Zeit (Sekunden). `stale: true` oder ein alter `ts` kennzeichnet das Widget als veraltet.
- `attention`: angezeigt werden die drei Punkte mit der höchsten Stufe, bei gleicher Stufe in der gelieferten Reihenfolge.

### Morgenbriefing: `GET <NAS>:7071/briefings.json`

```json
{
  "lastUpdated": "2026-12-04T05:52:06+01:00",
  "briefings": {
    "ki-tech": {
      "id": "ki-tech",
      "title": "KI & Tech News",
      "icon": "cpu",
      "date": "2026-12-04",
      "updatedAt": "2026-12-04T05:05:45+01:00",
      "headline": "Eine Überschrift des Tages",
      "content": "## KI & Tech Briefing – 04.12.2026\n\nEin einleitender Absatz, der als Kurztext erscheint.\n\n### Top-Meldungen\n…"
    }
  }
}
```

- `content` ist Markdown. Der erste Absatz nach der Überschrift wird für das Widget zu einem Kurztext von etwa 220 Zeichen gekürzt; die App zeigt den vollen Text.
- Symbol, Kurzname und Farbe der Widgets hängen an der `id` und sind für `ki-tech`, `llm`, `huggingface` und `nahost` fest hinterlegt (`Widgets/Morgenbriefing.swift`);
  andere Kennungen bekommen ein allgemeines Symbol und ihren Titel. Das Feld `icon` wird nicht gelesen.
- Angezeigt wird das zuletzt aktualisierte Briefing zuerst.

### Messreihen für die KI-Werkstatt (optional)

Das Widget „KI-Werkstatt“ liest zusätzlich die Ergebnisse einer Messreihe aus dem Ordner `MESSREIHEN_ORDNER`: Unterordner `JJJJMMTT-HHMMSS` mit je einer
`results.jsonl` (eine JSON-Zeile je Lauf mit `task`, `model`, `rep` und `passed`). Ohne diesen Ordner zeigt das Widget an dieser Stelle „Messreihe nicht lesbar“
und der Rest funktioniert.
