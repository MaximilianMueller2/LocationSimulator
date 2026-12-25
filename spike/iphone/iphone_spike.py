"""GroupLocation, Phase 1b: Kann ein PC den Standort eines iPhones setzen, ändern und zurücksetzen?

    python iphone_spike.py vorbereiten            einmalig, iPhone per USB-Kabel
    python iphone_spike.py test --verbindung usb  geführter Test mit Kabel
    python iphone_spike.py test --verbindung wlan geführter Test ohne Kabel
    python iphone_spike.py zuruecksetzen          Notfall: echten Standort wiederherstellen

Das Ergebnis landet in einer Textdatei, ohne Geräte-ID und ohne Gerätenamen.
Nur ein Test. In Phase 4 ersetzt der richtige PC-Helfer dieses Skript.

SPDX-License-Identifier: GPL-3.0-or-later   (nutzt pymobiledevice3)
"""

import argparse
import asyncio
import contextlib
import logging
import os
import platform
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

from packaging.version import Version
from pymobiledevice3 import exceptions as pmd
from pymobiledevice3.lockdown import create_using_mobdev2, create_using_usbmux
from pymobiledevice3.remote.tunnel_service import CoreDeviceTunnelProxy
from pymobiledevice3.remote.userspace_tunnel import TunnelProvider, UserspaceRsdTunnel
from pymobiledevice3.services.amfi import AmfiService
from pymobiledevice3.services.dvt.instruments.dvt_provider import DvtProvider
from pymobiledevice3.services.dvt.instruments.location_simulation import LocationSimulation
from pymobiledevice3.usbmux import list_devices

MIN_IOS = Version("17.4")
ORT_A = ("Berlin, Brandenburger Tor", 52.51628, 13.37771)
ORT_B = ("Paris, Eiffelturm", 48.85837, 2.29448)
ZEITLIMIT = 40  # Sekunden für Verbindungsaufbau und einzelne Befehle


class Abbruch(Exception):
    """Fehler mit einer Erklärung, die der Nutzer direkt umsetzen kann."""


def erklaere(fehler: BaseException) -> str:
    """Übersetzt typische Fehler. Unbekannte Fehler zeigen nur ihren Typ, damit keine Geräte-ID im Text steht."""
    if isinstance(fehler, Abbruch):
        return str(fehler)
    texte = (
        (pmd.PairingDialogResponsePendingError, "Auf dem iPhone „Vertrauen“ tippen, Code eingeben, dann erneut starten."),
        (pmd.UserDeniedPairingError, "„Nicht vertrauen“ wurde getippt. Kabel ziehen, neu einstecken, „Vertrauen“ wählen."),
        (pmd.PasswordRequiredError, "Bitte das iPhone entsperren und erneut starten."),
        (pmd.DeveloperModeIsNotEnabledError, "Der Entwicklermodus ist aus. Zuerst „vorbereiten“ ausführen."),
        (pmd.NotPairedError, "Dieser PC ist noch nicht gekoppelt. Zuerst „vorbereiten“ mit Kabel ausführen."),
        (pmd.DeviceNotFoundError, "iPhone nicht gefunden. Bei WLAN: gleiches WLAN, iPhone entsperrt, VPN-Status prüfen."),
        (pmd.NoDeviceConnectedError, "Kein iPhone gefunden. Kabel prüfen, iPhone entsperren."),
        (pmd.MuxException, "Der Apple-Dienst antwortet nicht. Windows: iTunes von apple.com installieren, PC neu starten."),
        (pmd.InvalidServiceError, f"Das iPhone bietet den Dienst nicht an. iOS {MIN_IOS} oder neuer und Entwicklermodus nötig."),
        ((TimeoutError, asyncio.TimeoutError), "Zeitüberschreitung, das iPhone hat nicht geantwortet."),
        (OSError, "Verbindung zum iPhone oder zum Apple-Dienst fehlgeschlagen."),
    )
    for typ, text in texte:
        if isinstance(fehler, typ):
            return f"{text} [{type(fehler).__name__}]"
    return f"Unerwarteter Fehler [{type(fehler).__name__}]"


async def frage(text: str) -> str:
    """Eingabe in einem Thread, damit die Verbindung zum iPhone dabei weiterläuft."""
    return (await asyncio.to_thread(input, text)).strip()


async def ja_nein(text: str) -> str:
    while True:
        antwort = (await frage(f"  ? {text} (j = ja, n = nein, u = unklar): ")).lower()
        if antwort in ("j", "n", "u"):
            return {"j": "ja", "n": "NEIN", "u": "unklar"}[antwort]


async def finde_usb() -> str:
    udids = sorted({g.serial for g in await list_devices() if g.is_usb})
    if not udids:
        raise pmd.NoDeviceConnectedError()
    if len(udids) > 1:
        raise Abbruch("Es sind mehrere iPhones angesteckt. Für den Test bitte nur eines anstecken.")
    return udids[0]


MERKDATEI = Path.home() / ".grouplocation-spike-udid"


def gemerkte_udid() -> str:
    try:
        return MERKDATEI.read_text(encoding="ascii").strip()
    except OSError:
        raise Abbruch("Für WLAN zuerst einmal „vorbereiten“ mit Kabel ausführen.") from None


async def oeffne_lockdown(verbindung: str, udid: str):
    if verbindung == "usb":
        return await create_using_usbmux(serial=udid, connection_type="USB")
    try:
        return await create_using_mobdev2(udid=udid, timeout=10)
    except (pmd.DeviceNotFoundError, pmd.NoDeviceConnectedError):
        # Zweiter Weg: der Apple-Dienst des PCs kennt das iPhone im WLAN schon.
        return await create_using_usbmux(serial=udid, connection_type="Network", autopair=False)


class Sitzung:
    """Hält Tunnel und Standortdienst offen. Endet die Sitzung, endet voraussichtlich auch die Simulation."""

    def __init__(self, verbindung: str, udid: str) -> None:
        self.verbindung, self.udid = verbindung, udid
        self._stapel = contextlib.AsyncExitStack()
        self.standort = None

    async def _anbieter(self) -> TunnelProvider:
        lockdown = await oeffne_lockdown(self.verbindung, self.udid)
        try:
            return TunnelProvider(await CoreDeviceTunnelProxy.create(lockdown), lockdown)
        except BaseException:
            await lockdown.close()
            raise

    async def oeffnen(self) -> float:
        start = time.monotonic()
        try:
            async with asyncio.timeout(ZEITLIMIT):
                rsd = await self._stapel.enter_async_context(UserspaceRsdTunnel(provider_factory=self._anbieter))
                dvt = await self._stapel.enter_async_context(DvtProvider(rsd))
                self.standort = await self._stapel.enter_async_context(LocationSimulation(dvt))
        except BaseException:
            await self.schliessen()
            raise
        return time.monotonic() - start

    async def setzen(self, ort) -> float:
        start = time.monotonic()
        async with asyncio.timeout(ZEITLIMIT):
            await self.standort.set(ort[1], ort[2])
        return time.monotonic() - start

    async def zuruecksetzen(self) -> None:
        async with asyncio.timeout(ZEITLIMIT):
            await self.standort.clear()
        await asyncio.sleep(1)  # Der Befehl kommt ohne Antwort. Kurz warten, bevor die Verbindung schließt.

    async def schliessen(self) -> None:
        # Nach einem Abbruch schlägt das Schließen oft fehl. Das ist hier ohne Bedeutung.
        with contextlib.suppress(Exception):
            async with asyncio.timeout(10):
                await self._stapel.aclose()
        self._stapel = contextlib.AsyncExitStack()
        self.standort = None


async def vorbereiten() -> None:
    print("1. iPhone suchen (Kabel, entsperrt) ...")
    udid = await finde_usb()
    print("   gefunden. Falls das iPhone fragt: „Vertrauen“ tippen und Code eingeben.")
    async with await create_using_usbmux(serial=udid, connection_type="USB", pair_timeout=90) as lockdown:
        version = lockdown.product_version
        print(f"2. iOS {version}")
        if Version(version) < MIN_IOS:
            raise Abbruch(f"Bitte das iPhone zuerst auf iOS {MIN_IOS} oder neuer aktualisieren.")
        print("3. Verbindung über WLAN erlauben ...")
        await lockdown.set_enable_wifi_connections(True)
        MERKDATEI.write_text(udid, encoding="ascii")
        if await lockdown.get_developer_mode_status():
            print("4. Entwicklermodus ist an.\n\nAlles bereit. Weiter mit: test --verbindung usb")
            return
        await AmfiService(lockdown).reveal_developer_mode_option_in_ui()
    print(
        "4. Der Entwicklermodus ist noch AUS. Bitte auf dem iPhone:\n"
        "   Einstellungen > Datenschutz & Sicherheit > ganz unten „Entwicklermodus“ > einschalten.\n"
        "   Das iPhone startet neu und fragt danach noch einmal. Bestätigen, Code eingeben.\n"
        "   Dann diesen Befehl wiederholen."
    )


class Protokoll:
    def __init__(self, verbindung: str, vpn: str, ios: str) -> None:
        self.kopf = (verbindung, vpn, ios)
        self.zeilen: list[tuple[str, str]] = []

    def notiere(self, schritt: str, ergebnis: str) -> None:
        self.zeilen.append((schritt, ergebnis))
        print(f"  -> {schritt}: {ergebnis}")

    def speichern(self) -> Path:
        verbindung, vpn, ios = self.kopf
        pfad = Path(f"ergebnis-{verbindung}-vpn-{vpn.lower()}-{datetime.now():%Y%m%d-%H%M%S}.md")
        text = [
            f"### iPhone-Test: {verbindung.upper()}, VPN {vpn}",
            "",
            f"PC: {platform.system()} {platform.release()}, Python {platform.python_version()}, iOS {ios}",
            "",
            "| Schritt | Ergebnis |",
            "| --- | --- |",
            *(f"| {s} | {e} |" for s, e in self.zeilen),
            "",
        ]
        pfad.write_text("\n".join(text), encoding="utf-8")
        return pfad


def hart_abbrechen(verbindung: str, udid: str) -> int:
    """Setzt den Standort in einem zweiten Prozess, der sich danach ohne Aufräumen beendet (wie ein Absturz)."""
    return subprocess.run(
        [sys.executable, __file__, "_absturz", "--verbindung", verbindung],
        env={**os.environ, "GL_SPIKE_UDID": udid},
        timeout=ZEITLIMIT * 3,
        check=False,
    ).returncode


async def absturz(verbindung: str, udid: str) -> None:
    sitzung = Sitzung(verbindung, udid)
    await sitzung.oeffnen()
    await sitzung.setzen(ORT_A)
    await asyncio.sleep(3)
    os._exit(0)


async def testen(verbindung: str) -> None:
    udid = await finde_usb() if verbindung == "usb" else gemerkte_udid()
    if verbindung == "wlan":
        await frage("Kabel abziehen. iPhone und PC im selben WLAN, iPhone entsperrt. Dann Enter ... ")
    print("Auf dem iPhone die Karten-App öffnen und unten auf den Standort-Pfeil tippen.")
    print("Jetzt sollte dort dein echter Standort stehen.")
    vpn = "AN" if await ja_nein("Ist das WireGuard-VPN auf dem iPhone gerade eingeschaltet?") == "ja" else "AUS"

    async with asyncio.timeout(ZEITLIMIT):
        async with await oeffne_lockdown(verbindung, udid) as lockdown:
            ios = lockdown.product_version
            if not await lockdown.get_developer_mode_status():
                raise pmd.DeveloperModeIsNotEnabledError()
    protokoll = Protokoll(verbindung, vpn, ios)
    sitzung = Sitzung(verbindung, udid)
    try:
        print("\n[1/6] Setzen")
        protokoll.notiere("Verbindung aufgebaut", f"{await sitzung.oeffnen():.1f} s")
        protokoll.notiere("Befehl „setzen“ bestätigt", f"{await sitzung.setzen(ORT_A):.2f} s")
        protokoll.notiere("Karte zeigt Berlin", await ja_nein(f"Zeigt die Karte {ORT_A[0]}?"))

        print("\n[2/6] Ändern")
        protokoll.notiere("Befehl „ändern“ bestätigt", f"{await sitzung.setzen(ORT_B):.2f} s")
        protokoll.notiere("Karte zeigt Paris in unter 5 s", await ja_nein(f"Sprang die Karte in unter 5 Sekunden nach {ORT_B[0]}?"))

        print("\n[3/6] Halten: iPhone sperren, 2 Minuten warten, entsperren, Karte ansehen.")
        await frage("  Danach Enter ... ")
        protokoll.notiere("Hält 2 min bei gesperrtem iPhone", await ja_nein("Zeigt die Karte noch Paris?"))
        try:
            await sitzung.setzen(ORT_A)
            protokoll.notiere("Danach noch änderbar", await ja_nein("Zeigt die Karte jetzt wieder Berlin?"))
        except Exception as fehler:
            protokoll.notiere("Danach noch änderbar", f"NEIN: {erklaere(fehler)}")
            await sitzung.schliessen()
            await sitzung.oeffnen()
            await sitzung.setzen(ORT_A)

        print("\n[4/6] Verbindungsabbruch")
        was = "Kabel abziehen" if verbindung == "usb" else "Am iPhone das WLAN ausschalten"
        zurueck = "Kabel wieder einstecken" if verbindung == "usb" else "WLAN wieder einschalten"
        await frage(f"  {was}, 30 Sekunden warten, Karte ansehen. Danach Enter ... ")
        protokoll.notiere("Nach Abbruch steht die Karte noch auf Berlin", await ja_nein("Zeigt die Karte noch Berlin?"))
        try:
            await sitzung.setzen(ORT_B)
            protokoll.notiere("PC bemerkt den Abbruch", "NEIN, Befehl lief ohne Fehler durch")
        except Exception as fehler:
            protokoll.notiere("PC bemerkt den Abbruch", f"ja [{type(fehler).__name__}]")
        await sitzung.schliessen()
        await frage(f"  {zurueck}, iPhone entsperren, 15 Sekunden warten. Danach Enter ... ")
        protokoll.notiere("Neu verbunden", f"{await sitzung.oeffnen():.1f} s")
        await sitzung.setzen(ORT_B)
        protokoll.notiere("Nach Neuverbinden wieder änderbar", await ja_nein("Zeigt die Karte Paris?"))

        print("\n[5/6] Zurücksetzen")
        await sitzung.zuruecksetzen()
        await sitzung.schliessen()
        protokoll.notiere("Echter Standort ist zurück", await ja_nein("Zeigt die Karte nach etwa 30 Sekunden deinen ECHTEN Standort?"))

        print("\n[6/6] Absturz des Programms (wird nachgestellt, etwas Geduld)")
        code = await asyncio.to_thread(hart_abbrechen, verbindung, udid)
        protokoll.notiere("Absturz nachgestellt", "ja" if code == 0 else f"NEIN, Code {code}")
        protokoll.notiere("Nach Absturz steht die Karte auf Berlin", await ja_nein("Zeigt die Karte Berlin (also NICHT deinen echten Standort)?"))
        await sitzung.oeffnen()
        await sitzung.zuruecksetzen()
        protokoll.notiere("Nach Absturz wieder zurücksetzbar", await ja_nein("Zeigt die Karte deinen echten Standort?"))
    except Exception as fehler:
        protokoll.notiere("ABGEBROCHEN", erklaere(fehler))
        print("  Falls der Standort noch falsch ist: „zuruecksetzen“ ausführen oder das iPhone neu starten.")
    finally:
        await sitzung.schliessen()
        print(f"\nErgebnis gespeichert: {protokoll.speichern().resolve()}")


async def nur_zuruecksetzen(verbindung: str) -> None:
    udid = await finde_usb() if verbindung == "usb" else gemerkte_udid()
    sitzung = Sitzung(verbindung, udid)
    await sitzung.oeffnen()
    try:
        await sitzung.zuruecksetzen()
    finally:
        await sitzung.schliessen()
    print("Zurückgesetzt. Bitte in der Karten-App prüfen. Falls nicht: iPhone neu starten.")


def main() -> int:
    parser = argparse.ArgumentParser(description="iPhone-Standort-Test (Phase 1b)")
    parser.add_argument("befehl", choices=["vorbereiten", "test", "zuruecksetzen", "_absturz"], metavar="vorbereiten|test|zuruecksetzen")
    parser.add_argument("--verbindung", choices=["usb", "wlan"], default="usb")
    args = parser.parse_args()
    # Die Bibliothek nennt in ihren Meldungen Geräte-IDs. Der Test meldet Fehler selbst.
    logging.disable(logging.CRITICAL)
    if args.befehl == "vorbereiten":
        ablauf = vorbereiten()
    elif args.befehl == "test":
        ablauf = testen(args.verbindung)
    elif args.befehl == "zuruecksetzen":
        ablauf = nur_zuruecksetzen(args.verbindung)
    else:
        ablauf = absturz(args.verbindung, os.environ["GL_SPIKE_UDID"])
    # Unter Windows findet die Standard-Schleife keine Geräte im WLAN (siehe pymobiledevice3-Doku).
    schleife = asyncio.SelectorEventLoop if sys.platform == "win32" else None
    try:
        with asyncio.Runner(loop_factory=schleife) as runner:
            runner.run(ablauf)
    except KeyboardInterrupt:
        print("\nAbgebrochen. Falls der Standort noch falsch ist: „zuruecksetzen“ ausführen.")
        return 130
    except Exception as fehler:
        print(f"\nFEHLER: {erklaere(fehler)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
