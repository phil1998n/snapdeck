"""Generate a local Xcode project inside the isolated source tree."""
from pathlib import Path
import plistlib
import sys

project_name = "SnapDeckDirect"
root = Path.cwd()
project = root / (project_name + ".xcodeproj")
objects = {}
def obj(isa, **fields):
    key = f"{len(objects)+1:024X}"
    objects[key] = dict(isa=isa, **fields)
    return key

def configs(settings):
    configurations = []
    for name in ("Debug","Release"):
        configurations.append(obj("XCBuildConfiguration",name=name,buildSettings=dict(settings)))
    return obj("XCConfigurationList",buildConfigurations=configurations,defaultConfigurationIsVisible="0",defaultConfigurationName="Release")

top = obj("PBXGroup",children=[],sourceTree="<group>")
products = obj("PBXGroup",children=[],name="Products",sourceTree="<group>")
objects[top]["children"].append(products)
def source(path,kind):
    assert Path(path).is_file(), path
    ref = obj("PBXFileReference",lastKnownFileType=kind,path=str(path),sourceTree="SOURCE_ROOT")
    objects[top]["children"].append(ref)
    return ref

def phase(kind, refs, **settings):
    files = [obj("PBXBuildFile",fileRef=ref) for ref in refs]
    return obj("PBX"+kind+"BuildPhase",buildActionMask="2147483647",files=files,runOnlyForDeploymentPostprocessing="0",**settings)

def target(name, deps=(), resources=()):
    library = name=="LoginPolicy"
    main = name=="SnapDeck"
    extension = "archive.ar" if library else "wrapper.application"
    filename = "libLoginPolicy.a" if library else name+".app"
    prod = obj("PBXFileReference",explicitFileType=extension,includeInIndex="0",path=filename,sourceTree="BUILT_PRODUCTS_DIR")
    objects[products]["children"].append(prod)
    src = [source(p.relative_to(root),"sourcecode.swift") for p in sorted((root/"Sources"/name).rglob("*.swift"))]
    assert src
    phases = [phase("Sources",src),phase("Frameworks",[d[1] for d in deps[:1]])]
    settings = dict(PRODUCT_NAME=name,SKIP_INSTALL="NO" if main else "YES")
    if library:
        settings.update(DEFINES_MODULE="YES",PRODUCT_MODULE_NAME=name)
    else:
        info = "Resources/Info.plist" if main else "Resources/LoginInfo.plist"
        source(info,"text.plist.xml")
        metadata=plistlib.loads(Path(info).read_bytes())
        settings.update(INFOPLIST_FILE=info,GENERATE_INFOPLIST_FILE="NO",
                        PRODUCT_BUNDLE_IDENTIFIER=metadata["CFBundleIdentifier"],
                        CURRENT_PROJECT_VERSION=metadata["CFBundleVersion"],
                        MARKETING_VERSION=metadata["CFBundleShortVersionString"],
                        ENABLE_HARDENED_RUNTIME="YES",
                        ENABLE_APP_SANDBOX="NO",CODE_SIGN_STYLE="Manual",
                        INSTALL_PATH="$(LOCAL_APPS_DIR)",LD_RUNPATH_SEARCH_PATHS="$(inherited) @executable_path/../Frameworks")
        phases.append(phase("Resources",resources))
    if main:
        phases.append(phase("CopyFiles",[deps[1][1]],name="Embed Login Item",dstPath="Contents/Library/LoginItems",dstSubfolderSpec="1"))
    refs = [obj("PBXTargetDependency",target=d[0]) for d in deps]
    ident = obj("PBXNativeTarget",name=name,productName=name,productReference=prod,dependencies=refs,
                productType="com.apple.product-type."+("library.static" if library else "application"),
                buildConfigurationList=configs(settings),buildPhases=phases,buildRules=[])
    return ident,prod

policy = target("LoginPolicy")
helper = target("SnapDeckLogin",[policy])
assets = [source(name,"text") for name in ["LICENSE","CREDITS.md","PRIVACY.md"]]
if Path("Brand").is_dir():
    assets.append(source("Brand/SnapDeck.icns","image.icns"))
    assets.extend(source("Brand/MenuBarTemplate"+suffix+".png","image.png") for suffix in ("","@2x","@3x"))
app = target("SnapDeck",[policy,helper],assets)
settings = dict(SDKROOT="macosx",MACOSX_DEPLOYMENT_TARGET="14.0",ARCHS="arm64",SWIFT_VERSION="5.0",
                CLANG_ENABLE_MODULES="YES",CLANG_ENABLE_OBJC_ARC="YES",SWIFT_COMPILATION_MODE="wholemodule",
                DEBUG_INFORMATION_FORMAT="dwarf-with-dsym",ENABLE_USER_SCRIPT_SANDBOXING="YES",
                STRIP_INSTALLED_PRODUCT="YES",SWIFT_OPTIMIZATION_LEVEL="-O",SWIFT_ACTIVE_COMPILATION_CONDITIONS="$(inherited)")
cfg = configs(settings)
debug=objects[cfg]["buildConfigurations"][0]
objects[debug]["buildSettings"].update(SWIFT_OPTIMIZATION_LEVEL="-Onone",SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG")
project_id = obj("PBXProject",attributes=dict(BuildIndependentTargetsInParallel="YES"),buildConfigurationList=cfg,
                 compatibilityVersion="Xcode 14.0",developmentRegion="de",knownRegions=["de","en","Base"],
                 mainGroup=top,productRefGroup=products,projectDirPath="",projectRoot="",
                 targets=[app[0],helper[0],policy[0]])
scheme=project/"xcshareddata/xcschemes"
scheme.mkdir(parents=True,exist_ok=True)
(project/"project.pbxproj").write_bytes(plistlib.dumps(dict(archiveVersion="1",classes={},objectVersion="56",
                                                            objects=objects,rootObject=project_id)))
(scheme/(project_name+".xcscheme")).write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries>
      <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
        <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app[0]}" BuildableName="SnapDeck.app" BlueprintName="SnapDeck" ReferencedContainer="container:{project_name}.xcodeproj"/>
      </BuildActionEntry>
    </BuildActionEntries>
  </BuildAction>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="NO"/>
</Scheme>
''')
