#!/usr/bin/env python3
"""Generates ios/Laydio.xcodeproj: Laydio for iPhone and iPad.

The app compiles the Laydio sources in place from ../apple/Sources/Laydio (listed in SharedSources.txt, which Scripts/update-sources.py
writes), Chromaprint from ../apple/Sources/CChromaprint, and the iOS-only files in ios/Laydio. No Xcode project is edited by hand.

    python3 Scripts/update-sources.py && python3 Scripts/generate-project.py

Three targets: Laydio (the app), LaydioWidgets (widgets, Live Activity and Dynamic Island: ios/Widgets) and LaydioWatch (the Apple Watch app: ios/Watch). Signing is manual and set per
target here (the profiles "Laydio iOS Development", "Laydio Widgets Development", "Laydio Watch Development"), so xcodebuild needs no signing flags. LAYDIO_CARPLAY=1 adds the CarPlay
scene and entitlement: only after Apple grants the CarPlay (audio) entitlement and the profile includes it.
"""
import hashlib, os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SHARED_ROOT = "../apple/Sources/Laydio"
CHROMAPRINT_ROOT = "../apple/Sources/CChromaprint"
APP_DIR = "Laydio"
PROJECT = "Laydio"
BUNDLE_ID = "com.laydio.music"
WIDGET_BUNDLE_ID = "com.laydio.music.widgets"
WATCH_BUNDLE_ID = "com.laydio.music.watchkitapp"
SHARED_PLATFORM = ["LaydioSharedState.swift", "LaydioPlayActivity.swift", "LaydioControlIntents.swift"]
CARPLAY = os.environ.get("LAYDIO_CARPLAY") == "1"
DEPLOYMENT = "18.0"
import subprocess, pathlib
_bump = pathlib.Path(__file__).resolve().parent.parent.parent / "apple/Scripts/bump-build.py"
# The version people see stays the same until the App Store release; only the build number changes (one counter shared with the Mac app).
VERSION = "1.0"
_, BUILD = subprocess.check_output(["python3", "-I", str(_bump)], text=True).split()


def oid(*parts):
    return hashlib.md5("|".join(parts).encode()).hexdigest()[:24].upper()


def find_team():
    if os.environ.get("LAYDIO_TEAM"):
        return os.environ["LAYDIO_TEAM"]
    for path, rx in ((os.path.join(ROOT, ".signing-team"), None), (os.path.join(ROOT, f"{PROJECT}.xcodeproj", "project.pbxproj"), r"DEVELOPMENT_TEAM = (\w+);")):
        if os.path.exists(path):
            text = open(path).read()
            m = re.search(rx, text) if rx else re.match(r"\s*(\w+)", text)
            if m:
                return m.group(1)
    return None


TEAM = find_team()

# Built-in service keys: the same generated files the Mac app uses (apple/Scripts/gen-builtin-key.py), compiled in only when present.
subprocess.run([sys.executable, "-I", os.path.join(ROOT, "..", "apple", "Scripts", "gen-builtin-key.py")], check=True, stdout=subprocess.DEVNULL)
BUILTIN_FLAG = ""
for _file, _flag in (("GeneratedTMDB", "LAYDIO_BUILTIN_TMDB"), ("GeneratedFanart", "LAYDIO_BUILTIN_FANART"), ("GeneratedLastFM", "LAYDIO_BUILTIN_LASTFM"),
                     ("GeneratedLastFMSecret", "LAYDIO_BUILTIN_LASTFM_SECRET"), ("GeneratedAcoustID", "LAYDIO_BUILTIN_ACOUSTID"), ("GeneratedSetlistFM", "LAYDIO_BUILTIN_SETLISTFM"), ("GeneratedCommunityLyrics", "LAYDIO_BUILTIN_COMMUNITY_LYRICS")):
    if os.path.exists(os.path.join(ROOT, SHARED_ROOT, "Generated", _file + ".swift")):
        BUILTIN_FLAG += " " + _flag

shared = [l.strip() for l in open(os.path.join(ROOT, "SharedSources.txt")) if l.strip() and not l.startswith("#")]
for f in shared:
    if not os.path.exists(os.path.join(ROOT, SHARED_ROOT, f)):
        sys.exit("missing shared file: " + f)
shared += sorted("Generated/" + f for f in os.listdir(os.path.join(ROOT, SHARED_ROOT, "Generated")) if f.endswith(".swift")) if os.path.isdir(os.path.join(ROOT, SHARED_ROOT, "Generated")) else []
chroma = []
for dp, dn, fn in os.walk(os.path.join(ROOT, CHROMAPRINT_ROOT)):
    for f in fn:
        if f.endswith((".cpp", ".c")):
            chroma.append(os.path.relpath(os.path.join(dp, f), os.path.join(ROOT, CHROMAPRINT_ROOT)))
chroma.sort()
app_swift = sorted(os.path.relpath(os.path.join(dp, f), os.path.join(ROOT, APP_DIR)) for dp, dn, fn in os.walk(os.path.join(ROOT, APP_DIR)) for f in fn if f.endswith(".swift"))

objs = []


def add(i, comment, body):
    objs.append((i, comment, body))


def file_ref(path, kind=None, tree="<group>"):
    i = oid("fileref", path, tree)
    n = os.path.basename(path)
    ext = n.rsplit(".", 1)[-1] if "." in n else ""
    t = kind or {"swift": "sourcecode.swift", "plist": "text.plist.xml", "xcassets": "folder.assetcatalog", "cpp": "sourcecode.cpp.cpp", "c": "sourcecode.c.c"}.get(ext, "text")
    add(i, n, f'isa = PBXFileReference; lastKnownFileType = {t}; path = "{path}"; sourceTree = "{tree}";')
    return i


def build_file(ref, label, phase):
    i = oid("buildfile", ref, phase)
    add(i, f"{label} in {phase}", f"isa = PBXBuildFile; fileRef = {ref};")
    return i


def group(name, children, path=None):
    i = oid("group", name, path or "", str(len(children)), "".join(children)[:40])
    p = f'path = "{path}"; ' if path else ""
    add(i, name, f'isa = PBXGroup; children = ({", ".join(children)}); {p}name = "{name}"; sourceTree = "<group>";')
    return i


def tree_group(name, files, base_path, phase_files, phase):
    tree = {}
    for f in files:
        node = tree
        for d in f.split("/")[:-1]:
            node = node.setdefault(d, {})
        node[f.split("/")[-1]] = None

    def make(nm, node, path):
        kids = []
        for k in sorted(node, key=lambda s: (node[s] is None, s.lower())):
            if node[k] is None:
                ref = file_ref(k)
                kids.append(ref)
                if k.endswith((".swift", ".cpp", ".c")):
                    phase_files.append(build_file(ref, k, phase))
            else:
                kids.append(make(k, node[k], k))
        return group(nm, kids, path=path)

    return make(name, tree, base_path)


sources = []
shared_group = tree_group("Laydio (shared sources)", shared, SHARED_ROOT, sources, "Sources")
chroma_group = tree_group("CChromaprint", chroma, CHROMAPRINT_ROOT, sources, "Sources")
app_group = tree_group("Laydio (iOS)", app_swift, APP_DIR, sources, "Sources")

res_refs, res_files = [], []
for r in ("Assets.xcassets",):
    if os.path.isdir(os.path.join(ROOT, APP_DIR, r)):
        ref = file_ref(f"{APP_DIR}/{r}", kind="folder.assetcatalog", tree="SOURCE_ROOT"); res_refs.append(ref); res_files.append(build_file(ref, r, "Resources"))
if os.path.isfile(os.path.join(ROOT, APP_DIR, "PrivacyInfo.xcprivacy")):
    ref = file_ref(f"{APP_DIR}/PrivacyInfo.xcprivacy", kind="text.xml", tree="SOURCE_ROOT"); res_refs.append(ref); res_files.append(build_file(ref, "PrivacyInfo.xcprivacy", "Resources"))
for code in ("en", "hi", "te"):
    ref = file_ref(f"../apple/Resources/Localization/{code}.lproj", kind="folder", tree="SOURCE_ROOT"); res_refs.append(ref); res_files.append(build_file(ref, f"{code}.lproj", "Resources"))
if os.path.isdir(os.path.join(ROOT, "../apple/Resources/Models")):
    ref = file_ref("../apple/Resources/Models", kind="folder", tree="SOURCE_ROOT"); res_refs.append(ref); res_files.append(build_file(ref, "Models", "Resources"))
ref = file_ref("../apple/Resources/Notices", kind="folder", tree="SOURCE_ROOT"); res_refs.append(ref); res_files.append(build_file(ref, "Notices", "Resources"))
plist_ref = file_ref(f"{APP_DIR}/Info.plist", kind="text.plist.xml", tree="SOURCE_ROOT")
products_ref = oid("product")
add(products_ref, f"{PROJECT}.app", f'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "{PROJECT}.app"; sourceTree = BUILT_PRODUCTS_DIR;')
widget_product = oid("product", "widgets")
add(widget_product, "LaydioWidgets.appex", 'isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = "LaydioWidgets.appex"; sourceTree = BUILT_PRODUCTS_DIR;')
watch_product = oid("product", "watch")
add(watch_product, "LaydioWatch.app", 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "LaydioWatch.app"; sourceTree = BUILT_PRODUCTS_DIR;')
products_group = group("Products", [products_ref, widget_product, watch_product])


_ext_refs = {}


def ext_files(paths, phase):
    """File references for an extension target's sources. A file two targets share has one reference (listed in the first group only) and one build file per target."""
    refs, builds = [], []
    for path in paths:
        if path not in _ext_refs:
            _ext_refs[path] = file_ref(path, tree="SOURCE_ROOT"); refs.append(_ext_refs[path])
        builds.append(build_file(_ext_refs[path], os.path.basename(path), phase))
    return refs, builds


PLATFORM_DIR = SHARED_ROOT + "/Platform/Shared/"
widget_srcs = ["Widgets/LaydioWidgets.swift"] + [PLATFORM_DIR + f for f in SHARED_PLATFORM]
watch_srcs = ["Watch/LaydioWatchApp.swift", PLATFORM_DIR + "LaydioSharedState.swift"]
widget_refs, widget_builds = ext_files(widget_srcs, "WidgetSources")
watch_refs, watch_builds = ext_files(watch_srcs, "WatchSources")
widget_plist, watch_plist = file_ref("Widgets/Info.plist", kind="text.plist.xml", tree="SOURCE_ROOT"), file_ref("Watch/Info.plist", kind="text.plist.xml", tree="SOURCE_ROOT")
widget_ent = file_ref("Widgets/Widgets.entitlements", kind="text.plist.entitlements", tree="SOURCE_ROOT")
widgets_group = group("Laydio Widgets", widget_refs + [widget_plist, widget_ent])
watch_assets = file_ref("Watch/Assets.xcassets", kind="folder.assetcatalog", tree="SOURCE_ROOT")
watch_res_files = [build_file(watch_assets, "Assets.xcassets", "Resources")]
watch_group = group("Laydio Watch", watch_refs + [watch_plist, watch_assets])
main_group = group("Root", [shared_group, chroma_group, app_group, widgets_group, watch_group] + res_refs + [plist_ref, products_group])

sources_phase = oid("phase", "sources")
add(sources_phase, "Sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({", ".join(sources)}); runOnlyForDeploymentPostprocessing = 0;')
res_phase = oid("phase", "resources")
add(res_phase, "Resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({", ".join(res_files)}); runOnlyForDeploymentPostprocessing = 0;')
fw_phase = oid("phase", "frameworks")
add(fw_phase, "Frameworks", 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')

common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "CLANG_CXX_LANGUAGE_STANDARD": '"c++17"',
    "GCC_NO_COMMON_BLOCKS": "YES", "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT, "SDKROOT": "iphoneos", "SWIFT_VERSION": "6.0",
    "TARGETED_DEVICE_FAMILY": '"1,2"', "SUPPORTS_MACCATALYST": "NO", "COPY_PHASE_STRIP": "NO",
    "HEADER_SEARCH_PATHS": '("$(SRCROOT)/../apple/Sources/CChromaprint", "$(SRCROOT)/../apple/Sources/CChromaprint/include")', "SWIFT_INCLUDE_PATHS": '"$(SRCROOT)/CChromaprint"',
    "GCC_PREPROCESSOR_DEFINITIONS": '"HAVE_CONFIG_H=1 CHROMAPRINT_NODLL=1 $(inherited)"', "OTHER_LDFLAGS": '"-framework Accelerate"',
}
proj_debug = dict(common, **{"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0", "ONLY_ACTIVE_ARCH": "YES",
                             "SWIFT_ACTIVE_COMPILATION_CONDITIONS": f'"DEBUG{BUILTIN_FLAG} $(inherited)"', "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"'})
proj_release = dict(common, **{"DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"', "ENABLE_NS_ASSERTIONS": "NO", "SWIFT_COMPILATION_MODE": "wholemodule",
                               "SWIFT_ACTIVE_COMPILATION_CONDITIONS": f'"{BUILTIN_FLAG.strip()} $(inherited)"', "SWIFT_OPTIMIZATION_LEVEL": '"-O"'})
ENT_FILE = f"{APP_DIR}/Laydio.entitlements"
PLIST_FILE = f"{APP_DIR}/Info.plist"
if CARPLAY:
    import plistlib
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    with open(os.path.join(ROOT, ENT_FILE), "rb") as f: ent = plistlib.load(f)
    ent["com.apple.developer.carplay-audio"] = True
    with open(os.path.join(ROOT, "build", "Laydio-CarPlay.entitlements"), "wb") as f: plistlib.dump(ent, f)
    with open(os.path.join(ROOT, PLIST_FILE), "rb") as f: info = plistlib.load(f)
    manifest = info.setdefault("UIApplicationSceneManifest", {})
    manifest.setdefault("UISceneConfigurations", {})["CPTemplateApplicationSceneSessionRoleApplication"] = [{
        "UISceneConfigurationName": "CarPlay", "UISceneDelegateClassName": "Laydio.LaydioCarPlaySceneDelegate"}]
    with open(os.path.join(ROOT, "build", "Info-CarPlay.plist"), "wb") as f: plistlib.dump(info, f)
    ENT_FILE, PLIST_FILE = "build/Laydio-CarPlay.entitlements", "build/Info-CarPlay.plist"
SIGN = {"CODE_SIGN_STYLE": "Manual", "CODE_SIGN_IDENTITY": '"Apple Development"'}

target_common = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "CODE_SIGN_ENTITLEMENTS": ENT_FILE, "CURRENT_PROJECT_VERSION": BUILD,
    "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": PLIST_FILE, "PROVISIONING_PROFILE_SPECIFIER": '"Laydio iOS Development"', **SIGN, "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks"',
    "MARKETING_VERSION": VERSION, "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID, "PRODUCT_NAME": '"$(TARGET_NAME)"', "SWIFT_EMIT_LOC_STRINGS": "NO",
}
widget_common = {
    "CODE_SIGN_ENTITLEMENTS": "Widgets/Widgets.entitlements", "CURRENT_PROJECT_VERSION": BUILD, "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "Widgets/Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"', "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": WIDGET_BUNDLE_ID, "PRODUCT_NAME": '"$(TARGET_NAME)"', "SKIP_INSTALL": "YES", "SWIFT_EMIT_LOC_STRINGS": "NO",
    "APPLICATION_EXTENSION_API_ONLY": "YES", "PROVISIONING_PROFILE_SPECIFIER": '"Laydio Widgets Development"', **SIGN,
}
watch_common = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "CURRENT_PROJECT_VERSION": BUILD, "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "Watch/Info.plist", "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": WATCH_BUNDLE_ID, "PRODUCT_NAME": '"$(TARGET_NAME)"', "SDKROOT": "watchos", "SKIP_INSTALL": "YES", "SUPPORTED_PLATFORMS": '"watchos watchsimulator"',
    "SWIFT_EMIT_LOC_STRINGS": "NO", "TARGETED_DEVICE_FAMILY": "4", "WATCHOS_DEPLOYMENT_TARGET": "11.0", "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks"',
    "PROVISIONING_PROFILE_SPECIFIER": '"Laydio Watch Development"', **SIGN,
}
if TEAM:
    for _d in (target_common, widget_common, watch_common):
        _d["DEVELOPMENT_TEAM"] = TEAM


def settings(d):
    return "{" + " ".join(f"{k} = {v};" for k, v in sorted(d.items())) + "}"


pd, pr, td, tr = oid("cfg", "proj", "Debug"), oid("cfg", "proj", "Release"), oid("cfg", "target", "Debug"), oid("cfg", "target", "Release")
add(pd, "Debug", f'isa = XCBuildConfiguration; buildSettings = {settings(proj_debug)}; name = Debug;')
add(pr, "Release", f'isa = XCBuildConfiguration; buildSettings = {settings(proj_release)}; name = Release;')
add(td, "Debug", f'isa = XCBuildConfiguration; buildSettings = {settings(target_common)}; name = Debug;')
add(tr, "Release", f'isa = XCBuildConfiguration; buildSettings = {settings(target_common)}; name = Release;')
pl, tl = oid("cfglist", "proj"), oid("cfglist", "target")
add(pl, f'Build configuration list for PBXProject "{PROJECT}"', f'isa = XCConfigurationList; buildConfigurations = ({pd}, {pr}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
add(tl, f'Build configuration list for PBXNativeTarget "{PROJECT}"', f'isa = XCConfigurationList; buildConfigurations = ({td}, {tr}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
def extra_target(key, name, product, ptype, common, extra_defs, build_files, plist_files=(), resource_files=()):
    """A target with one Sources phase (and an empty Frameworks phase), its two configurations and their list."""
    tid = oid("target", key)
    cfgs = []
    for cfg in ("Debug", "Release"):
        c = oid("cfg", key, cfg); cfgs.append(c)
        settings_d = dict(common)
        if extra_defs: settings_d["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = f'"{extra_defs} $(inherited)"'
        add(c, cfg, f'isa = XCBuildConfiguration; buildSettings = {settings(settings_d)}; name = {cfg};')
    lst = oid("cfglist", key)
    add(lst, f'Build configuration list for PBXNativeTarget "{name}"', f'isa = XCConfigurationList; buildConfigurations = ({cfgs[0]}, {cfgs[1]}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    sp, fp = oid("phase", key, "sources"), oid("phase", key, "frameworks")
    add(sp, "Sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({", ".join(build_files)}); runOnlyForDeploymentPostprocessing = 0;')
    add(fp, "Frameworks", 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
    phases = f"{sp}, {fp}"
    if resource_files:
        rp = oid("phase", key, "resources")
        add(rp, "Resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({", ".join(resource_files)}); runOnlyForDeploymentPostprocessing = 0;')
        phases += f", {rp}"
    add(tid, name, f'isa = PBXNativeTarget; buildConfigurationList = {lst}; buildPhases = ({phases}); buildRules = (); dependencies = (); name = "{name}"; productName = "{name}"; productReference = {product}; productType = "{ptype}";')
    return tid


widget_target = extra_target("widgets", "LaydioWidgets", widget_product, "com.apple.product-type.app-extension", widget_common, "LAYDIO_WIDGET", widget_builds)
watch_target = extra_target("watch", "LaydioWatch", watch_product, "com.apple.product-type.application", watch_common, "", watch_builds, resource_files=watch_res_files)
project = oid("project")


def dependency(tid, name):
    proxy, dep = oid("proxy", tid), oid("dep", tid)
    add(proxy, "PBXContainerItemProxy", f'isa = PBXContainerItemProxy; containerPortal = {project} /* Project object */; proxyType = 1; remoteGlobalIDString = {tid}; remoteInfo = "{name}";')
    add(dep, "PBXTargetDependency", f'isa = PBXTargetDependency; target = {tid}; targetProxy = {proxy};')
    return dep


embed_ext_file = oid("buildfile", "embed", "widgets")
add(embed_ext_file, "LaydioWidgets.appex in Embed Foundation Extensions", f'isa = PBXBuildFile; fileRef = {widget_product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};')
embed_ext = oid("phase", "embed", "extensions")
add(embed_ext, "Embed Foundation Extensions", f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_ext_file}); name = "Embed Foundation Extensions"; runOnlyForDeploymentPostprocessing = 0;')
embed_watch_file = oid("buildfile", "embed", "watch")
add(embed_watch_file, "LaydioWatch.app in Embed Watch Content", f'isa = PBXBuildFile; fileRef = {watch_product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};')
embed_watch = oid("phase", "embed", "watch")
add(embed_watch, "Embed Watch Content", f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = "$(CONTENTS_FOLDER_PATH)/Watch"; dstSubfolderSpec = 16; files = ({embed_watch_file}); name = "Embed Watch Content"; runOnlyForDeploymentPostprocessing = 0;')
target = oid("target")
add(target, PROJECT, f'isa = PBXNativeTarget; buildConfigurationList = {tl}; buildPhases = ({sources_phase}, {fw_phase}, {res_phase}, {embed_ext}, {embed_watch}); buildRules = (); dependencies = ({dependency(widget_target, "LaydioWidgets")}, {dependency(watch_target, "LaydioWatch")}); name = "{PROJECT}"; productName = "{PROJECT}"; productReference = {products_ref}; productType = "com.apple.product-type.application";')
add(project, "Project object", f'isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 2700; LastUpgradeCheck = 2700;}}; buildConfigurationList = {pl}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, hi, te, Base); mainGroup = {main_group}; productRefGroup = {products_group}; projectDirPath = ""; projectRoot = ""; targets = ({target}, {widget_target}, {watch_target});')

out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {"]
for s in ["PBXBuildFile", "PBXContainerItemProxy", "PBXCopyFilesBuildPhase", "PBXFileReference", "PBXFrameworksBuildPhase", "PBXGroup", "PBXNativeTarget", "PBXProject", "PBXResourcesBuildPhase", "PBXSourcesBuildPhase", "PBXTargetDependency", "XCBuildConfiguration", "XCConfigurationList"]:
    rows = [(i, c, b) for i, c, b in objs if f"isa = {s};" in b]
    if rows:
        out.append(f"\n/* Begin {s} section */")
        out += [f"\t\t{i} /* {c} */ = {{{b}}};" for i, c, b in sorted(rows)]
        out.append(f"/* End {s} section */")
out += ["\t};", f"\trootObject = {project} /* Project object */;", "}", ""]
proj_dir = os.path.join(ROOT, f"{PROJECT}.xcodeproj")
os.makedirs(os.path.join(proj_dir, "xcshareddata", "xcschemes"), exist_ok=True)
open(os.path.join(proj_dir, "project.pbxproj"), "w").write("\n".join(out))
ref = f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target}" BuildableName = "{PROJECT}.app" BlueprintName = "{PROJECT}" ReferencedContainer = "container:{PROJECT}.xcodeproj"></BuildableReference>'
open(os.path.join(proj_dir, "xcshareddata", "xcschemes", f"{PROJECT}.xcscheme"), "w").write(f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2700" version = "1.7">
  <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES"><BuildActionEntries><BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
  <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES"><BuildableProductRunnable runnableDebuggingMode = "0">{ref}</BuildableProductRunnable></LaunchAction>
  <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
""")
print(f"wrote {proj_dir}  ({len(shared)} shared files, {len(chroma)} Chromaprint files, {len(app_swift)} iOS files)")
