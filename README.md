# Ukrainian Warfare

Sparatutto in terza persona per Android, in stile battle royale. Un piccolo villaggio di casette circondato da un bosco, con canali, ponti e rocce. Si gioca da soldato NATO (mimetica grigia) contro 4 soldati russi (mimetica verde) comandati dal telefono: tutti partono disarmati, anche i nemici, che devono perlustrare le case per trovare un'arma. Vince chi resta in piedi.

Progetto personale, non destinato a store.

## Modalità

- **Giocatore singolo**: tu contro 4 nemici.
- **Partita a due in Wi-Fi**: due telefoni sulla stessa rete combattono insieme contro i 4 nemici. Uno preme «Crea partita Wi-Fi», l'altro «Unisciti Wi-Fi»: la partita compare da sola nell'elenco. Se non compare, si scrive l'indirizzo mostrato sul telefono di chi ha creato la partita.

## Regole

- Movimento: corsa a 5 m/s; in ginocchio metà velocità, a terra un quarto. Si può saltare.
- Tre posti per le armi: arma lunga, arma personale, coltello. Senza coltello si combatte a mani nude.
- Le armi si trovano con un solo caricatore; le scatole di munizioni sono sparse nelle case, vicino alle rocce e nel bosco. I nemici eliminati lasciano a terra il loro equipaggiamento.
- Armatura: parte da 100 e assorbe il 60% del danno al corpo finché non si azzera. Non se ne trovano altre.
- I colpi alla testa fanno più danno e ignorano l'armatura.
- Case a uno o due piani in scala reale (soffitti a 3,2 m): porte che si aprono e chiudono, finestre senza vetri, scale interne, arredi.
- I soldati sono modellati in scala reale (1,80 m), con posture e animazioni calcolate dal gioco.

| Arma | Tipo | Danno | Fuoco | Mirino | Caricatore |
|---|---|---|---|---|---|
| Sudden Death | fucile da cecchino | elevatissimo | colpo singolo | 6x | 8 |
| Terminator | mitragliatore pesante | elevato | raffica | 2x | 40 |
| Wasp | mitragliatore leggero | medio | raffica | 2x | 60 |
| Desert Eagle | pistola | medio | colpo singolo | 1x | 12 |
| Coltello | corpo a corpo | alto, doppio alle spalle | — | — | — |

## Installazione sul telefono

Dal telefono [scarica l'APK](https://github.com/emilianoviecca/ukrainianWarfare/raw/main/apk/UkrainianWarfare.apk), aprilo e autorizza l'installazione da quella sorgente. Dalla versione 0.5 il gioco si installa come app nuova: la vecchia versione di Hostomel si può disinstallare.

## Struttura

| Percorso | Contenuto |
|---|---|
| `scripts/world.gd` | Mappa: terreno, villaggio, case con porte e scale, bosco, canali, ponti, rocce, navigazione dei nemici |
| `scripts/soldier.gd` | Base comune a giocatori e nemici: vita, armatura, posture, colpi alla testa |
| `scripts/humanoid.gd` | Modello del soldato, armi in mano, animazioni |
| `scripts/player.gd` | Giocatore, armi, mirini, camera in terza persona |
| `scripts/bot.gd` | Intelligenza dei nemici |
| `scripts/main.gd` | Regole di partita, oggetti a terra, porte, sincronizzazione di rete |
| `scripts/net.gd` | Ricerca e collegamento della partita in Wi-Fi |
| `scripts/hud.gd` | Comandi touch, interfaccia, menu e sala d'attesa |
| `scripts/weapons.gd` | Caratteristiche delle armi |
| `scripts/autotest.gd` | Collaudo automatico (escluso dall'APK) |
| `tools/make_assets.py` | Genera texture, mimetiche, icone e suoni |
| `tools/sign_apk.py` | Firma l'APK (schema v2) senza Android SDK |

## Compilazione

Serve Godot 4.4.1 con i modelli di esportazione Android. L'APK viene esportato non firmato e poi firmato da `tools/sign_apk.py`.

```bash
GODOT=/percorso/godot KEYSTORE=/percorso/release.keystore KEY_PASS=password tools/build_apk.sh
```

Conserva sempre lo stesso keystore: un APK firmato con una chiave diversa non si installa sopra la versione precedente. Il keystore non va mai inserito nel repository.

## Collaudo

```bash
godot --headless --fixed-fps 60 -- --test=play   # posture, salto, scale, acqua, porte, raccolta, danni
godot --headless --fixed-fps 60 -- --test=sim    # partita simulata contro i nemici
godot --headless -- --test=nethost &  godot --headless -- --test=netclient   # due telefoni simulati
xvfb-run godot --resolution 1600x720 -- --test=visual --out=/tmp/shots       # immagini di controllo
```

## Crediti

Soldati, armi, texture, suoni, case, alberi e rocce sono generati via codice.
