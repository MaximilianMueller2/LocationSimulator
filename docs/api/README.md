# API-Vertrag

- [openapi.yaml](openapi.yaml): alle REST-Aufrufe (OpenAPI 3.1)
- [ws-messages.schema.json](ws-messages.schema.json): Nachrichten, die der Server über den WebSocket schickt
- [examples/](examples/): Beispielnachrichten, die gegen das Schema geprüft sind

Beispieladressen sind Platzhalter. Der Vertrag ist ein Entwurf bis zur Freigabe von Phase 0.

## Wer darf was?

| Aktion | Ohne Konto | Mitglied | Anführer | PC-Helfer |
| --- | :---: | :---: | :---: | :---: |
| Gruppe anlegen (mit Einrichtungscode) | ja | | | |
| Beitritt anfragen (mit Einmalcode) | ja | | | |
| Gruppe und Mitglieder sehen | | ja | ja | |
| Gruppenstandort lesen | | ja | ja | ja |
| Gruppenstandort setzen | | | ja | |
| Einladen, bestätigen, entfernen, Rolle übertragen, auflösen | | | ja | |
| Austreten | | ja | erst nach Übertragung | |
| VPN-Daten abrufen, App-Status melden, Helfer koppeln | | ja | ja | |
| Helfer-Status melden | | | | ja |

Diese Tabelle ist die Vorlage für die Rechte-Tests in Phase 2: jede leere Zelle muss abgelehnt werden.

## Ablauf: Beitritt

```mermaid
sequenceDiagram
    participant M as Neues Mitglied
    participant S as Server
    participant A as Anführer
    participant G as Gateway
    A->>S: Einladung erzeugen
    S-->>A: Einmalcode und QR (24 h)
    M->>M: WireGuard-Schlüssel erzeugen
    M->>S: Beitritt anfragen (Code, öffentlicher Schlüssel)
    S-->>A: neue Anfrage
    A->>S: bestätigen
    S->>G: Peer hinzufügen
    M->>S: Zugang abholen
    S-->>M: Tokens und VPN-Daten
```

## Ablauf: App öffnen

```mermaid
stateDiagram-v2
    [*] --> VPN
    VPN --> IP_Prüfung: Handshake da
    IP_Prüfung --> Gruppe: IP ist die des Heimservers
    Gruppe --> Standort: WebSocket-Snapshot da
    Standort --> Aktiv: Standort gesetzt
    Aktiv --> VPN: Tunnel ausgefallen (Warnung)
    Aktiv --> Gruppe: Verbindung weg (Standort halten, veraltet)
```

Jeder Schritt kann scheitern und zeigt dann einen Fehlertext und „Erneut versuchen“. Beim Anführer
entfällt das Setzen des Standorts.
