#!/usr/bin/env python3
"""Erzeugt MeineWidgets.xcodeproj (App plus Widget-Erweiterung für iPhone und iPad) und iOS/Widget/WidgetBuendel.swift.

Aufruf (im Projektordner):  python3 -I tools/xcodeprojekt.py

Das Projekt benutzt dieselben Quelldateien wie der Mac-Bau (Basis/, Widgets/, App/Pruefung.swift …); nur die Hülle liegt in iOS/.
Es enthält KEINE persönlichen Werte: Kennung und Team kommen beim Bauen über Argumente von ios-bauen.sh
(MW_KENNUNG, DEVELOPMENT_TEAM). Welche Widgets enthalten sind, steht in WIDGETS.
"""
import hashlib
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent

# Widgets der iOS-Fassung (Dateiname ohne .swift, Klassenname vor „Widget“). Abhängigkeiten werden ergänzt.
WIDGETS = ["Heute", "Kalender", "Wetter", "LageAmpel", "InfrastrukturPuls", "NetzInternet", "KiWerkstatt", "Morgenbriefing"]
ABHAENGIG = {"Heute": ["Kalender", "Wetter"]}

APP_ZIEL = "MeineWidgets"
EXT_ZIEL = "MeineWidgetsWidget"
PROJEKT = ROOT / "MeineWidgets.xcodeproj"


def uid(name: str) -> str:
    return hashlib.md5(name.encode("utf-8")).hexdigest()[:24].upper()


def q(s: str) -> str:
    return s if re.fullmatch(r"[A-Za-z0-9_./]+", s) else '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def swift_dateien(ordner: str) -> list[str]:
    return sorted(str(p.relative_to(ROOT)) for p in (ROOT / ordner).glob("*.swift"))


def widget_dateien() -> list[str]:
    namen = []
    for n in WIDGETS:
        for dazu in ABHAENGIG.get(n, []) + [n]:
            if dazu not in namen:
                namen.append(dazu)
    return [f"Widgets/{n}.swift" for n in namen]


def buendel_schreiben() -> None:
    zeilen = "\n".join(f"        {n}Widget()" for n in WIDGETS)
    (ROOT / "iOS/Widget/WidgetBuendel.swift").write_text(
        "import WidgetKit\nimport SwiftUI\n\n"
        "// Einstiegspunkt der Widget-Erweiterung auf iPhone und iPad. Die Liste der Widgets steht in tools/xcodeprojekt.py (WIDGETS)\n"
        "// und wird von dort in diese Datei geschrieben, damit Projekt und Bündel nicht auseinanderlaufen.\n\n"
        "@main\nstruct MeineWidgetsIOSBuendel: WidgetBundle {\n    var body: some Widget {\n" + zeilen + "\n    }\n}\n",
        encoding="utf-8")


def main() -> None:
    buendel_schreiben()
    basis = swift_dateien("Basis")
    konf = ["build/Konfiguration.swift"]
    # App: Basis, Konfiguration, Kalender (für die Auswahl der Kalender), gemeinsamer App-Code und die iOS-Hülle
    app_quellen = basis + konf + ["Widgets/Kalender.swift", "App/Pruefung.swift", "App/Zustand.swift", "App/Markdown.swift"] + swift_dateien("iOS/App")
    ext_quellen = basis + konf + widget_dateien() + ["iOS/Widget/WidgetBuendel.swift"]
    alle = sorted(set(app_quellen + ext_quellen))
    plists = ["iOS/App/Info.plist", "iOS/Widget/Info.plist"]
    katalog = "iOS/App/Assets.xcassets"

    # IDs
    p_projekt = uid("projekt")
    p_main, p_prod = uid("gruppe:main"), uid("gruppe:produkte")
    p_app, p_ext = uid("ziel:app"), uid("ziel:ext")
    p_app_prod, p_ext_prod = uid("produkt:app"), uid("produkt:ext")
    cfg_proj, cfg_app, cfg_ext = uid("cfgliste:projekt"), uid("cfgliste:app"), uid("cfgliste:ext")
    ph = {k: uid("phase:" + k) for k in ["app-src", "app-fw", "app-res", "app-embed", "ext-src", "ext-fw", "ext-res"]}
    dep, proxy = uid("abhaengigkeit"), uid("proxy")
    bf_embed = uid("bf:embed")
    fr = {pfad: uid("datei:" + pfad) for pfad in alle + plists + [katalog]}
    bf_katalog = uid("bf:katalog")
    bf_app = {pfad: uid("bf:app:" + pfad) for pfad in app_quellen}
    bf_ext = {pfad: uid("bf:ext:" + pfad) for pfad in ext_quellen}

    o = []  # Objekte als Text, nach Abschnitten
    def abschnitt(name, zeilen):
        o.append(f"/* Begin {name} section */")
        o.extend(zeilen)
        o.append(f"/* End {name} section */\n")

    z = []
    for pfad in app_quellen:
        z.append(f"\t\t{bf_app[pfad]} /* {pathlib.Path(pfad).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fr[pfad]} /* {pathlib.Path(pfad).name} */; }};")
    for pfad in ext_quellen:
        z.append(f"\t\t{bf_ext[pfad]} /* {pathlib.Path(pfad).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fr[pfad]} /* {pathlib.Path(pfad).name} */; }};")
    z.append(f"\t\t{bf_katalog} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {fr[katalog]} /* Assets.xcassets */; }};")
    z.append(f"\t\t{bf_embed} /* {EXT_ZIEL}.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {p_ext_prod} /* {EXT_ZIEL}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")
    abschnitt("PBXBuildFile", z)

    abschnitt("PBXContainerItemProxy", [
        f"\t\t{proxy} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {p_projekt} /* Project object */;\n"
        f"\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {p_ext};\n\t\t\tremoteInfo = {EXT_ZIEL};\n\t\t}};"])

    abschnitt("PBXCopyFilesBuildPhase", [
        f"\t\t{ph['app-embed']} /* Embed Foundation Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"\";\n"
        f"\t\t\tdstSubfolderSpec = 13;\n\t\t\tfiles = (\n\t\t\t\t{bf_embed} /* {EXT_ZIEL}.appex in Embed Foundation Extensions */,\n\t\t\t);\n"
        f"\t\t\tname = \"Embed Foundation Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

    z = []
    for pfad in alle:
        z.append(f"\t\t{fr[pfad]} /* {pathlib.Path(pfad).name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = {q(pathlib.Path(pfad).name)}; path = {q(pfad)}; sourceTree = SOURCE_ROOT; }};")
    for pfad in plists:
        z.append(f"\t\t{fr[pfad]} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = {q('Info-' + pathlib.Path(pfad).parent.name + '.plist')}; path = {q(pfad)}; sourceTree = SOURCE_ROOT; }};")
    z.append(f"\t\t{fr[katalog]} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; name = Assets.xcassets; path = {q(katalog)}; sourceTree = SOURCE_ROOT; }};")
    z.append(f"\t\t{p_app_prod} /* {APP_ZIEL}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_ZIEL}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    z.append(f"\t\t{p_ext_prod} /* {EXT_ZIEL}.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = {EXT_ZIEL}.appex; sourceTree = BUILT_PRODUCTS_DIR; }};")
    abschnitt("PBXFileReference", z)

    abschnitt("PBXFrameworksBuildPhase", [
        f"\t\t{ph['app-fw']} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
        f"\t\t{ph['ext-fw']} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

    # Gruppen: je Ordner eine
    gruppen = {}
    for pfad in alle + plists + [katalog]:
        gruppen.setdefault(str(pathlib.Path(pfad).parent), []).append(pfad)
    z = []
    kinder = []
    for ordner in sorted(gruppen):
        gid = uid("gruppe:" + ordner)
        kinder.append((gid, ordner))
        inhalt = "".join(f"\t\t\t\t{fr[p]} /* {pathlib.Path(p).name} */,\n" for p in sorted(gruppen[ordner]))
        z.append(f"\t\t{gid} /* {ordner} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{inhalt}\t\t\t);\n\t\t\tname = {q(ordner)};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
    z.append(f"\t\t{p_prod} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{p_app_prod} /* {APP_ZIEL}.app */,\n\t\t\t\t{p_ext_prod} /* {EXT_ZIEL}.appex */,\n\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
    k = "".join(f"\t\t\t\t{g} /* {n} */,\n" for g, n in kinder) + f"\t\t\t\t{p_prod} /* Products */,\n"
    z.append(f"\t\t{p_main} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{k}\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
    abschnitt("PBXGroup", z)

    def ziel(pid, name, prod, typ, phasen, cfg, deps):
        ph_text = "".join(f"\t\t\t\t{p} /* {n} */,\n" for p, n in phasen)
        dep_text = "".join(f"\t\t\t\t{d} /* PBXTargetDependency */,\n" for d in deps)
        return (f"\t\t{pid} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {cfg};\n\t\t\tbuildPhases = (\n{ph_text}\t\t\t);\n"
                f"\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n{dep_text}\t\t\t);\n\t\t\tname = {name};\n\t\t\tproductName = {name};\n"
                f"\t\t\tproductReference = {prod};\n\t\t\tproductType = \"{typ}\";\n\t\t}};")
    abschnitt("PBXNativeTarget", [
        ziel(p_app, APP_ZIEL, p_app_prod, "com.apple.product-type.application",
             [(ph["app-src"], "Sources"), (ph["app-fw"], "Frameworks"), (ph["app-res"], "Resources"), (ph["app-embed"], "Embed Foundation Extensions")], cfg_app, [dep]),
        ziel(p_ext, EXT_ZIEL, p_ext_prod, "com.apple.product-type.app-extension",
             [(ph["ext-src"], "Sources"), (ph["ext-fw"], "Frameworks"), (ph["ext-res"], "Resources")], cfg_ext, []),
    ])

    abschnitt("PBXProject", [
        f"\t\t{p_projekt} /* Project object */ = {{\n\t\t\tisa = PBXProject;\n\t\t\tattributes = {{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n"
        f"\t\t\t\tLastSwiftUpdateCheck = 1500;\n\t\t\t\tLastUpgradeCheck = 1500;\n\t\t\t}};\n\t\t\tbuildConfigurationList = {cfg_proj};\n"
        f"\t\t\tcompatibilityVersion = \"Xcode 14.0\";\n\t\t\tdevelopmentRegion = de;\n\t\t\thasScannedForEncodings = 0;\n"
        f"\t\t\tknownRegions = (\n\t\t\t\tde,\n\t\t\t\ten,\n\t\t\t\tBase,\n\t\t\t);\n\t\t\tmainGroup = {p_main};\n\t\t\tproductRefGroup = {p_prod} /* Products */;\n"
        f"\t\t\tprojectDirPath = \"\";\n\t\t\tprojectRoot = \"\";\n\t\t\ttargets = (\n\t\t\t\t{p_app} /* {APP_ZIEL} */,\n\t\t\t\t{p_ext} /* {EXT_ZIEL} */,\n\t\t\t);\n\t\t}};"])

    abschnitt("PBXResourcesBuildPhase", [
        f"\t\t{ph['app-res']} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t\t{bf_katalog} /* Assets.xcassets in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
        f"\t\t{ph['ext-res']} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

    def quellphase(key, quellen, bf):
        dateien = "".join(f"\t\t\t\t{bf[p]} /* {pathlib.Path(p).name} in Sources */,\n" for p in quellen)
        return f"\t\t{ph[key]} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{dateien}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"
    abschnitt("PBXSourcesBuildPhase", [quellphase("app-src", app_quellen, bf_app), quellphase("ext-src", ext_quellen, bf_ext)])

    abschnitt("PBXTargetDependency", [
        f"\t\t{dep} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {p_ext} /* {EXT_ZIEL} */;\n\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;\n\t\t}};"])

    def cfg(cid, name, einstellungen):
        text = "".join(f"\t\t\t\t{k} = {v};\n" for k, v in einstellungen)
        return f"\t\t{cid} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{text}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};"

    gemeinsam = [("ALWAYS_SEARCH_USER_PATHS", "NO"), ("CLANG_ENABLE_MODULES", "YES"), ("CODE_SIGN_STYLE", "Automatic"),
                 ("CURRENT_PROJECT_VERSION", "1"), ("ENABLE_USER_SCRIPT_SANDBOXING", "NO"), ("IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
                 ("MARKETING_VERSION", "0.1"), ("MW_KENNUNG", q("local.beispiel")), ("SDKROOT", "iphoneos"),
                 ("SWIFT_VERSION", "5.0"), ("TARGETED_DEVICE_FAMILY", q("1,2"))]
    proj_debug = gemeinsam + [("ONLY_ACTIVE_ARCH", "YES"), ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"), ("SWIFT_OPTIMIZATION_LEVEL", q("-Onone"))]
    proj_release = gemeinsam + [("SWIFT_COMPILATION_MODE", "wholemodule"), ("SWIFT_OPTIMIZATION_LEVEL", q("-O")), ("VALIDATE_PRODUCT", "YES")]
    app_set = [("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"), ("GENERATE_INFOPLIST_FILE", "NO"), ("INFOPLIST_FILE", q("iOS/App/Info.plist")),
               ("LD_RUNPATH_SEARCH_PATHS", '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t)'),
               ("PRODUCT_BUNDLE_IDENTIFIER", q("$(MW_KENNUNG).meinewidgets.ios")), ("PRODUCT_NAME", q("$(TARGET_NAME)"))]
    ext_set = [("APPLICATION_EXTENSION_API_ONLY", "YES"), ("GENERATE_INFOPLIST_FILE", "NO"), ("INFOPLIST_FILE", q("iOS/Widget/Info.plist")),
               ("LD_RUNPATH_SEARCH_PATHS", '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t\t"@executable_path/../../Frameworks",\n\t\t\t\t)'),
               ("PRODUCT_BUNDLE_IDENTIFIER", q("$(MW_KENNUNG).meinewidgets.ios.widget")), ("PRODUCT_NAME", q("$(TARGET_NAME)")), ("SKIP_INSTALL", "YES")]
    abschnitt("XCBuildConfiguration", [
        cfg(uid("cfg:proj:Debug"), "Debug", proj_debug), cfg(uid("cfg:proj:Release"), "Release", proj_release),
        cfg(uid("cfg:app:Debug"), "Debug", app_set), cfg(uid("cfg:app:Release"), "Release", app_set),
        cfg(uid("cfg:ext:Debug"), "Debug", ext_set), cfg(uid("cfg:ext:Release"), "Release", ext_set)])

    def liste(lid, name, art):
        return (f"\t\t{lid} /* Build configuration list for {art} \"{name}\" */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n"
                f"\t\t\t\t{uid('cfg:' + name_key[lid] + ':Debug')} /* Debug */,\n\t\t\t\t{uid('cfg:' + name_key[lid] + ':Release')} /* Release */,\n\t\t\t);\n"
                f"\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};")
    name_key = {cfg_proj: "proj", cfg_app: "app", cfg_ext: "ext"}
    abschnitt("XCConfigurationList", [liste(cfg_proj, "MeineWidgets", "PBXProject"), liste(cfg_app, APP_ZIEL, "PBXNativeTarget"), liste(cfg_ext, EXT_ZIEL, "PBXNativeTarget")])

    text = ("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n\n" + "\n".join(o) +
            f"\t}};\n\trootObject = {p_projekt} /* Project object */;\n}}\n")
    (PROJEKT).mkdir(exist_ok=True)
    (PROJEKT / "project.pbxproj").write_text(text, encoding="utf-8")
    print(f"geschrieben: {PROJEKT.relative_to(ROOT)} (App: {len(app_quellen)} Dateien, Erweiterung: {len(ext_quellen)} Dateien, Widgets: {', '.join(WIDGETS)})")


if __name__ == "__main__":
    main()
