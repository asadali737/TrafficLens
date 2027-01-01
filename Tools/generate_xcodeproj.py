#!/usr/bin/env python3
"""Generates TrafficLens.xcodeproj/project.pbxproj.

The project is intentionally small: one macOS app target that links the local
TrafficLensKit Swift package (FlowStore and ProxyCore products).
"""

import os
import hashlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT_DIR = os.path.join(ROOT, "TrafficLens.xcodeproj")
PBXPROJ = os.path.join(PROJECT_DIR, "project.pbxproj")

APP_DIR = os.path.join(ROOT, "App", "TrafficLens")
TESTS_DIR = os.path.join(ROOT, "App", "TrafficLensTests")
UITESTS_DIR = os.path.join(ROOT, "App", "TrafficLensUITests")


def discover_sources() -> list[str]:
    """Every Swift file in the app target, grouped root → Support → Views/<group>."""
    sources = []
    for name in sorted(os.listdir(APP_DIR)):
        if name.endswith(".swift"):
            sources.append(name)
    for folder in ("Support", "Views"):
        directory = os.path.join(APP_DIR, folder)
        if not os.path.isdir(directory):
            continue
        for root, dirs, files in os.walk(directory):
            dirs.sort()
            for name in sorted(files):
                if name.endswith(".swift"):
                    relative = os.path.relpath(os.path.join(root, name), APP_DIR)
                    sources.append(relative.replace(os.sep, "/"))
    return sources


def view_groups() -> list[str]:
    """Subfolders of Views, in display order."""
    directory = os.path.join(APP_DIR, "Views")
    if not os.path.isdir(directory):
        return []
    return sorted(
        name for name in os.listdir(directory)
        if os.path.isdir(os.path.join(directory, name))
    )


APP_SOURCES = discover_sources()


def discover_test_sources(directory: str) -> list[str]:
    """Every Swift file in a test target folder."""
    if not os.path.isdir(directory):
        return []
    return sorted(name for name in os.listdir(directory) if name.endswith(".swift"))


UNIT_TEST_SOURCES = discover_test_sources(TESTS_DIR)
UI_TEST_SOURCES = discover_test_sources(UITESTS_DIR)

RESOURCES = ["Assets.xcassets"]
OTHER_FILES = ["Info.plist", "TrafficLens.entitlements"]



def uid(key: str) -> str:
    """Deterministic 24-character hex identifier."""
    digest = hashlib.sha1(key.encode("utf-8")).hexdigest().upper()
    return digest[:24]


def build_file_id(path: str) -> str:
    return uid("buildfile:" + path)


def file_ref_id(path: str) -> str:
    return uid("fileref:" + path)


def test_build_file_id(target: str, path: str) -> str:
    return uid(f"buildfile:{target}:{path}")


def test_file_ref_id(target: str, path: str) -> str:
    return uid(f"fileref:{target}:{path}")


def main() -> None:
    os.makedirs(PROJECT_DIR, exist_ok=True)

    project_id = uid("project")
    target_id = uid("target")
    main_group_id = uid("group:main")
    app_group_id = uid("group:app")
    support_group_id = uid("group:support")
    views_group_id = uid("group:views")
    products_group_id = uid("group:products")
    product_ref_id = uid("product:TrafficLens.app")
    sources_phase_id = uid("phase:sources")
    frameworks_phase_id = uid("phase:frameworks")
    resources_phase_id = uid("phase:resources")
    project_config_list_id = uid("configlist:project")
    target_config_list_id = uid("configlist:target")
    project_debug_id = uid("config:project:debug")
    project_release_id = uid("config:project:release")
    target_debug_id = uid("config:target:debug")
    target_release_id = uid("config:target:release")
    package_ref_id = uid("package:TrafficLensKit")
    flowstore_product_id = uid("product:FlowStore")
    proxycore_product_id = uid("product:ProxyCore")
    certificatekit_product_id = uid("product:CertificateKit")
    simulatorkit_product_id = uid("product:SimulatorKit")
    requestsender_product_id = uid("product:RequestSender")
    ruleengine_product_id = uid("product:RuleEngine")
    flowstore_build_id = uid("buildfile:FlowStore")
    proxycore_build_id = uid("buildfile:ProxyCore")
    certificatekit_build_id = uid("buildfile:CertificateKit")
    simulatorkit_build_id = uid("buildfile:SimulatorKit")
    requestsender_build_id = uid("buildfile:RequestSender")
    ruleengine_build_id = uid("buildfile:RuleEngine")
    unit_target_id = uid("target:TrafficLensTests")
    ui_target_id = uid("target:TrafficLensUITests")
    unit_product_ref_id = uid("product:TrafficLensTests.xctest")
    ui_product_ref_id = uid("product:TrafficLensUITests.xctest")
    unit_sources_phase_id = uid("phase:TrafficLensTests:sources")
    unit_frameworks_phase_id = uid("phase:TrafficLensTests:frameworks")
    unit_resources_phase_id = uid("phase:TrafficLensTests:resources")
    ui_sources_phase_id = uid("phase:TrafficLensUITests:sources")
    ui_frameworks_phase_id = uid("phase:TrafficLensUITests:frameworks")
    ui_resources_phase_id = uid("phase:TrafficLensUITests:resources")
    unit_config_list_id = uid("configlist:TrafficLensTests")
    ui_config_list_id = uid("configlist:TrafficLensUITests")
    unit_debug_id = uid("config:TrafficLensTests:debug")
    unit_release_id = uid("config:TrafficLensTests:release")
    ui_debug_id = uid("config:TrafficLensUITests:debug")
    ui_release_id = uid("config:TrafficLensUITests:release")
    unit_dependency_id = uid("dependency:TrafficLensTests")
    ui_dependency_id = uid("dependency:TrafficLensUITests")
    unit_proxy_id = uid("proxy:TrafficLensTests")
    ui_proxy_id = uid("proxy:TrafficLensUITests")
    unit_group_id = uid("group:TrafficLensTests")
    ui_group_id = uid("group:TrafficLensUITests")

    lines = []
    lines.append("// !$*UTF8*$!")
    lines.append("{")
    lines.append("\tarchiveVersion = 1;")
    lines.append("\tclasses = {")
    lines.append("\t};")
    lines.append("\tobjectVersion = 77;")
    lines.append("\tobjects = {")
    lines.append("")

    # PBXBuildFile
    lines.append("/* Begin PBXBuildFile section */")
    for path in APP_SOURCES:
        lines.append(
            f"\t\t{build_file_id(path)} /* {os.path.basename(path)} in Sources */ = "
            f"{{isa = PBXBuildFile; fileRef = {file_ref_id(path)} /* {os.path.basename(path)} */; }};"
        )
    for path in RESOURCES:
        lines.append(
            f"\t\t{build_file_id(path)} /* {os.path.basename(path)} in Resources */ = "
            f"{{isa = PBXBuildFile; fileRef = {file_ref_id(path)} /* {os.path.basename(path)} */; }};"
        )
    lines.append(
        f"\t\t{flowstore_build_id} /* FlowStore in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {flowstore_product_id} /* FlowStore */; }};"
    )
    lines.append(
        f"\t\t{proxycore_build_id} /* ProxyCore in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {proxycore_product_id} /* ProxyCore */; }};"
    )
    lines.append(
        f"\t\t{certificatekit_build_id} /* CertificateKit in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {certificatekit_product_id} /* CertificateKit */; }};"
    )
    lines.append(
        f"\t\t{simulatorkit_build_id} /* SimulatorKit in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {simulatorkit_product_id} /* SimulatorKit */; }};"
    )
    lines.append(
        f"\t\t{requestsender_build_id} /* RequestSender in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {requestsender_product_id} /* RequestSender */; }};"
    )
    lines.append(
        f"\t\t{ruleengine_build_id} /* RuleEngine in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {ruleengine_product_id} /* RuleEngine */; }};"
    )
    for path in UNIT_TEST_SOURCES:
        lines.append(
            f"\t\t{test_build_file_id('TrafficLensTests', path)} /* {os.path.basename(path)} in Sources */ = "
            f"{{isa = PBXBuildFile; fileRef = {test_file_ref_id('TrafficLensTests', path)} /* {os.path.basename(path)} */; }};"
        )
    for path in UI_TEST_SOURCES:
        lines.append(
            f"\t\t{test_build_file_id('TrafficLensUITests', path)} /* {os.path.basename(path)} in Sources */ = "
            f"{{isa = PBXBuildFile; fileRef = {test_file_ref_id('TrafficLensUITests', path)} /* {os.path.basename(path)} */; }};"
        )
    lines.append("/* End PBXBuildFile section */")
    lines.append("")

    # PBXFileReference
    lines.append("/* Begin PBXFileReference section */")
    for path in APP_SOURCES + RESOURCES + OTHER_FILES:
        name = os.path.basename(path)
        file_type = "sourcecode.swift"
        if path.endswith(".xcassets"):
            file_type = "folder.assetcatalog"
        elif path.endswith(".plist"):
            file_type = "text.plist.xml"
        elif path.endswith(".entitlements"):
            file_type = "text.plist.entitlements"
        lines.append(
            f"\t\t{file_ref_id(path)} /* {name} */ = "
            f"{{isa = PBXFileReference; lastKnownFileType = {file_type}; path = {name}; sourceTree = \"<group>\"; }};"
        )
    for path in UNIT_TEST_SOURCES:
        name = os.path.basename(path)
        lines.append(
            f"\t\t{test_file_ref_id('TrafficLensTests', path)} /* {name} */ = "
            f"{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = \"<group>\"; }};"
        )
    for path in UI_TEST_SOURCES:
        name = os.path.basename(path)
        lines.append(
            f"\t\t{test_file_ref_id('TrafficLensUITests', path)} /* {name} */ = "
            f"{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = \"<group>\"; }};"
        )
    lines.append(
        f"\t\t{product_ref_id} /* TrafficLens.app */ = "
        f"{{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; "
        f"path = TrafficLens.app; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    lines.append(
        f"\t\t{unit_product_ref_id} /* TrafficLensTests.xctest */ = "
        f"{{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; "
        f"path = TrafficLensTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    lines.append(
        f"\t\t{ui_product_ref_id} /* TrafficLensUITests.xctest */ = "
        f"{{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; "
        f"path = TrafficLensUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    lines.append("/* End PBXFileReference section */")
    lines.append("")

    # PBXContainerItemProxy
    lines.append("/* Begin PBXContainerItemProxy section */")
    for proxy_id in (unit_proxy_id, ui_proxy_id):
        lines.append(f"\t\t{proxy_id} /* PBXContainerItemProxy */ = {{")
        lines.append("\t\t\tisa = PBXContainerItemProxy;")
        lines.append(f"\t\t\tcontainerPortal = {project_id} /* Project object */;")
        lines.append("\t\t\tproxyType = 1;")
        lines.append(f"\t\t\tremoteGlobalIDString = {target_id};")
        lines.append("\t\t\tremoteInfo = TrafficLens;")
        lines.append("\t\t};")
    lines.append("/* End PBXContainerItemProxy section */")
    lines.append("")

    # PBXFrameworksBuildPhase
    lines.append("/* Begin PBXFrameworksBuildPhase section */")
    lines.append(f"\t\t{frameworks_phase_id} /* Frameworks */ = {{")
    lines.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    lines.append(f"\t\t\t\t{flowstore_build_id} /* FlowStore in Frameworks */,")
    lines.append(f"\t\t\t\t{proxycore_build_id} /* ProxyCore in Frameworks */,")
    lines.append(f"\t\t\t\t{certificatekit_build_id} /* CertificateKit in Frameworks */,")
    lines.append(f"\t\t\t\t{simulatorkit_build_id} /* SimulatorKit in Frameworks */,")
    lines.append(f"\t\t\t\t{requestsender_build_id} /* RequestSender in Frameworks */,")
    lines.append(f"\t\t\t\t{ruleengine_build_id} /* RuleEngine in Frameworks */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    for phase_id in (unit_frameworks_phase_id, ui_frameworks_phase_id):
        lines.append(f"\t\t{phase_id} /* Frameworks */ = {{")
        lines.append("\t\t\tisa = PBXFrameworksBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXFrameworksBuildPhase section */")
    lines.append("")

    # PBXGroup
    lines.append("/* Begin PBXGroup section */")
    lines.append(f"\t\t{main_group_id} = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{app_group_id} /* TrafficLens */,")
    lines.append(f"\t\t\t\t{unit_group_id} /* TrafficLensTests */,")
    lines.append(f"\t\t\t\t{ui_group_id} /* TrafficLensUITests */,")
    lines.append(f"\t\t\t\t{products_group_id} /* Products */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{app_group_id} /* TrafficLens */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for path in APP_SOURCES:
        if "/" not in path:
            name = os.path.basename(path)
            lines.append(f"\t\t\t\t{file_ref_id(path)} /* {name} */,")
    lines.append(f"\t\t\t\t{support_group_id} /* Support */,")
    lines.append(f"\t\t\t\t{views_group_id} /* Views */,")
    lines.append(f"\t\t\t\t{file_ref_id('Assets.xcassets')} /* Assets.xcassets */,")
    lines.append(f"\t\t\t\t{file_ref_id('Info.plist')} /* Info.plist */,")
    lines.append(f"\t\t\t\t{file_ref_id('TrafficLens.entitlements')} /* TrafficLens.entitlements */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = App/TrafficLens;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{support_group_id} /* Support */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for path in APP_SOURCES:
        if path.startswith("Support/"):
            name = os.path.basename(path)
            lines.append(f"\t\t\t\t{file_ref_id(path)} /* {name} */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Support;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{views_group_id} /* Views */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for path in APP_SOURCES:
        if path.startswith("Views/") and path.count("/") == 1:
            name = os.path.basename(path)
            lines.append(f"\t\t\t\t{file_ref_id(path)} /* {name} */,")
    for group in view_groups():
        lines.append(f"\t\t\t\t{uid('group:views:' + group)} /* {group} */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Views;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    for group in view_groups():
        group_id = uid("group:views:" + group)
        lines.append(f"\t\t{group_id} /* {group} */ = {{")
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for path in APP_SOURCES:
            if path.startswith(f"Views/{group}/"):
                name = os.path.basename(path)
                lines.append(f"\t\t\t\t{file_ref_id(path)} /* {name} */,")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tpath = {group};")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")

    for group_id, group_name, directory, sources in (
        (unit_group_id, "TrafficLensTests", "App/TrafficLensTests", UNIT_TEST_SOURCES),
        (ui_group_id, "TrafficLensUITests", "App/TrafficLensUITests", UI_TEST_SOURCES),
    ):
        lines.append(f"\t\t{group_id} /* {group_name} */ = {{")
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for path in sources:
            name = os.path.basename(path)
            lines.append(f"\t\t\t\t{test_file_ref_id(group_name, path)} /* {name} */,")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tpath = {directory};")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")

    lines.append(f"\t\t{products_group_id} /* Products */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{product_ref_id} /* TrafficLens.app */,")
    lines.append(f"\t\t\t\t{unit_product_ref_id} /* TrafficLensTests.xctest */,")
    lines.append(f"\t\t\t\t{ui_product_ref_id} /* TrafficLensUITests.xctest */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = Products;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    lines.append("/* End PBXGroup section */")
    lines.append("")

    # PBXNativeTarget
    lines.append("/* Begin PBXNativeTarget section */")
    lines.append(f"\t\t{target_id} /* TrafficLens */ = {{")
    lines.append("\t\t\tisa = PBXNativeTarget;")
    lines.append(f"\t\t\tbuildConfigurationList = {target_config_list_id} /* Build configuration list for PBXNativeTarget \"TrafficLens\" */;")
    lines.append("\t\t\tbuildPhases = (")
    lines.append(f"\t\t\t\t{sources_phase_id} /* Sources */,")
    lines.append(f"\t\t\t\t{frameworks_phase_id} /* Frameworks */,")
    lines.append(f"\t\t\t\t{resources_phase_id} /* Resources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tbuildRules = (")
    lines.append("\t\t\t);")
    lines.append("\t\t\tdependencies = (")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = TrafficLens;")
    lines.append("\t\t\tpackageProductDependencies = (")
    lines.append(f"\t\t\t\t{flowstore_product_id} /* FlowStore */,")
    lines.append(f"\t\t\t\t{proxycore_product_id} /* ProxyCore */,")
    lines.append(f"\t\t\t\t{certificatekit_product_id} /* CertificateKit */,")
    lines.append(f"\t\t\t\t{simulatorkit_product_id} /* SimulatorKit */,")
    lines.append(f"\t\t\t\t{requestsender_product_id} /* RequestSender */,")
    lines.append(f"\t\t\t\t{ruleengine_product_id} /* RuleEngine */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tproductName = TrafficLens;")
    lines.append(f"\t\t\tproductReference = {product_ref_id} /* TrafficLens.app */;")
    lines.append("\t\t\tproductType = \"com.apple.product-type.application\";")
    lines.append("\t\t};")
    for test_target_id, test_name, product_ref, config_list, sources_phase, frameworks_phase, resources_phase, dependency, product_type in (
        (
            unit_target_id,
            "TrafficLensTests",
            unit_product_ref_id,
            unit_config_list_id,
            unit_sources_phase_id,
            unit_frameworks_phase_id,
            unit_resources_phase_id,
            unit_dependency_id,
            "com.apple.product-type.bundle.unit-test",
        ),
        (
            ui_target_id,
            "TrafficLensUITests",
            ui_product_ref_id,
            ui_config_list_id,
            ui_sources_phase_id,
            ui_frameworks_phase_id,
            ui_resources_phase_id,
            ui_dependency_id,
            "com.apple.product-type.bundle.ui-testing",
        ),
    ):
        lines.append(f"\t\t{test_target_id} /* {test_name} */ = {{")
        lines.append("\t\t\tisa = PBXNativeTarget;")
        lines.append(f"\t\t\tbuildConfigurationList = {config_list} /* Build configuration list for PBXNativeTarget \"{test_name}\" */;")
        lines.append("\t\t\tbuildPhases = (")
        lines.append(f"\t\t\t\t{sources_phase} /* Sources */,")
        lines.append(f"\t\t\t\t{frameworks_phase} /* Frameworks */,")
        lines.append(f"\t\t\t\t{resources_phase} /* Resources */,")
        lines.append("\t\t\t);")
        lines.append("\t\t\tbuildRules = (")
        lines.append("\t\t\t);")
        lines.append("\t\t\tdependencies = (")
        lines.append(f"\t\t\t\t{dependency} /* PBXTargetDependency */,")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tname = {test_name};")
        lines.append(f"\t\t\tproductName = {test_name};")
        lines.append(f"\t\t\tproductReference = {product_ref} /* {test_name}.xctest */;")
        lines.append(f"\t\t\tproductType = \"{product_type}\";")
        lines.append("\t\t};")
    lines.append("/* End PBXNativeTarget section */")
    lines.append("")

    # PBXProject
    lines.append("/* Begin PBXProject section */")
    lines.append(f"\t\t{project_id} /* Project object */ = {{")
    lines.append("\t\t\tisa = PBXProject;")
    lines.append("\t\t\tattributes = {")
    lines.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    lines.append("\t\t\t\tLastSwiftUpdateCheck = 2700;")
    lines.append("\t\t\t\tLastUpgradeCheck = 2700;")
    lines.append("\t\t\t\tTargetAttributes = {")
    lines.append(f"\t\t\t\t\t{target_id} = {{")
    lines.append("\t\t\t\t\t\tCreatedOnToolsVersion = 27.0;")
    lines.append("\t\t\t\t\t};")
    for test_target_id in (unit_target_id, ui_target_id):
        lines.append(f"\t\t\t\t\t{test_target_id} = {{")
        lines.append("\t\t\t\t\t\tCreatedOnToolsVersion = 27.0;")
        lines.append(f"\t\t\t\t\t\tTestTargetID = {target_id};")
        lines.append("\t\t\t\t\t};")
    lines.append("\t\t\t\t};")
    lines.append("\t\t\t};")
    lines.append(f"\t\t\tbuildConfigurationList = {project_config_list_id} /* Build configuration list for PBXProject \"TrafficLens\" */;")
    lines.append("\t\t\tdevelopmentRegion = en;")
    lines.append("\t\t\thasScannedForEncodings = 0;")
    lines.append("\t\t\tknownRegions = (")
    lines.append("\t\t\t\ten,")
    lines.append("\t\t\t\tBase,")
    lines.append("\t\t\t);")
    lines.append(f"\t\t\tmainGroup = {main_group_id};")
    lines.append("\t\t\tminimizedProjectReferenceProxies = 1;")
    lines.append("\t\t\tpackageReferences = (")
    lines.append(f"\t\t\t\t{package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tpreferredProjectObjectVersion = 77;")
    lines.append(f"\t\t\tproductRefGroup = {products_group_id} /* Products */;")
    lines.append("\t\t\tprojectDirPath = \"\";")
    lines.append("\t\t\tprojectRoot = \"\";")
    lines.append("\t\t\ttargets = (")
    lines.append(f"\t\t\t\t{target_id} /* TrafficLens */,")
    lines.append(f"\t\t\t\t{unit_target_id} /* TrafficLensTests */,")
    lines.append(f"\t\t\t\t{ui_target_id} /* TrafficLensUITests */,")
    lines.append("\t\t\t);")
    lines.append("\t\t};")
    lines.append("/* End PBXProject section */")
    lines.append("")

    # PBXResourcesBuildPhase
    lines.append("/* Begin PBXResourcesBuildPhase section */")
    lines.append(f"\t\t{resources_phase_id} /* Resources */ = {{")
    lines.append("\t\t\tisa = PBXResourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for path in RESOURCES:
        lines.append(f"\t\t\t\t{build_file_id(path)} /* {os.path.basename(path)} in Resources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    for phase_id in (unit_resources_phase_id, ui_resources_phase_id):
        lines.append(f"\t\t{phase_id} /* Resources */ = {{")
        lines.append("\t\t\tisa = PBXResourcesBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXResourcesBuildPhase section */")
    lines.append("")

    # PBXSourcesBuildPhase
    lines.append("/* Begin PBXSourcesBuildPhase section */")
    lines.append(f"\t\t{sources_phase_id} /* Sources */ = {{")
    lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for path in APP_SOURCES:
        lines.append(f"\t\t\t\t{build_file_id(path)} /* {os.path.basename(path)} in Sources */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    for phase_id, target_name, sources in (
        (unit_sources_phase_id, "TrafficLensTests", UNIT_TEST_SOURCES),
        (ui_sources_phase_id, "TrafficLensUITests", UI_TEST_SOURCES),
    ):
        lines.append(f"\t\t{phase_id} /* Sources */ = {{")
        lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        for path in sources:
            lines.append(
                f"\t\t\t\t{test_build_file_id(target_name, path)} /* {os.path.basename(path)} in Sources */,"
            )
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXSourcesBuildPhase section */")
    lines.append("")

    # PBXTargetDependency
    lines.append("/* Begin PBXTargetDependency section */")
    for dependency_id, proxy_id in ((unit_dependency_id, unit_proxy_id), (ui_dependency_id, ui_proxy_id)):
        lines.append(f"\t\t{dependency_id} /* PBXTargetDependency */ = {{")
        lines.append("\t\t\tisa = PBXTargetDependency;")
        lines.append(f"\t\t\ttarget = {target_id} /* TrafficLens */;")
        lines.append(f"\t\t\ttargetProxy = {proxy_id} /* PBXContainerItemProxy */;")
        lines.append("\t\t};")
    lines.append("/* End PBXTargetDependency section */")
    lines.append("")

    # XCBuildConfiguration
    lines.append("/* Begin XCBuildConfiguration section */")
    lines.append(f"\t\t{project_debug_id} /* Debug */ = {{")
    lines.append("\t\t\tisa = XCBuildConfiguration;")
    lines.append("\t\t\tbuildSettings = {")
    lines.append("\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;")
    lines.append("\t\t\t\tCLANG_ENABLE_MODULES = YES;")
    lines.append("\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;")
    lines.append("\t\t\t\tCOPY_PHASE_STRIP = NO;")
    lines.append("\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;")
    lines.append("\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;")
    lines.append("\t\t\t\tENABLE_TESTABILITY = YES;")
    lines.append("\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;")
    lines.append("\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;")
    lines.append("\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (")
    lines.append("\t\t\t\t\t\"DEBUG=1\",")
    lines.append("\t\t\t\t\t\"$(inherited)\",")
    lines.append("\t\t\t\t);")
    lines.append("\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;")
    lines.append("\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;")
    lines.append("\t\t\t\tONLY_ACTIVE_ARCH = YES;")
    lines.append("\t\t\t\tSDKROOT = macosx;")
    lines.append("\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = \"DEBUG $(inherited)\";")
    lines.append("\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = \"-Onone\";")
    lines.append("\t\t\t\tSWIFT_STRICT_CONCURRENCY = complete;")
    lines.append("\t\t\t\tSWIFT_VERSION = 6.0;")
    lines.append("\t\t\t};")
    lines.append("\t\t\tname = Debug;")
    lines.append("\t\t};")

    lines.append(f"\t\t{project_release_id} /* Release */ = {{")
    lines.append("\t\t\tisa = XCBuildConfiguration;")
    lines.append("\t\t\tbuildSettings = {")
    lines.append("\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;")
    lines.append("\t\t\t\tCLANG_ENABLE_MODULES = YES;")
    lines.append("\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;")
    lines.append("\t\t\t\tCOPY_PHASE_STRIP = NO;")
    lines.append("\t\t\t\tDEBUG_INFORMATION_FORMAT = \"dwarf-with-dsym\";")
    lines.append("\t\t\t\tENABLE_NS_ASSERTIONS = NO;")
    lines.append("\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;")
    lines.append("\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;")
    lines.append("\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;")
    lines.append("\t\t\t\tONLY_ACTIVE_ARCH = NO;")
    lines.append("\t\t\t\tSDKROOT = macosx;")
    lines.append("\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;")
    lines.append("\t\t\t\tSWIFT_STRICT_CONCURRENCY = complete;")
    lines.append("\t\t\t\tSWIFT_VERSION = 6.0;")
    lines.append("\t\t\t};")
    lines.append("\t\t\tname = Release;")
    lines.append("\t\t};")

    target_settings = [
        "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
        "\t\t\t\tCODE_SIGN_ENTITLEMENTS = App/TrafficLens/TrafficLens.entitlements;",
        "\t\t\t\tCODE_SIGN_IDENTITY = \"-\";",
        "\t\t\t\tCODE_SIGN_STYLE = Manual;",
        "\t\t\t\tCOMBINE_HIDPI_IMAGES = YES;",
        "\t\t\t\tCURRENT_PROJECT_VERSION = 1;",
        "\t\t\t\tDEVELOPMENT_TEAM = \"\";",
        "\t\t\t\tENABLE_APP_SANDBOX = NO;",
        "\t\t\t\tENABLE_HARDENED_RUNTIME = YES;",
        "\t\t\t\tGENERATE_INFOPLIST_FILE = NO;",
        "\t\t\t\tINFOPLIST_FILE = App/TrafficLens/Info.plist;",
        "\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (",
        "\t\t\t\t\t\"$(inherited)\",",
        "\t\t\t\t\t\"@executable_path/../Frameworks\",",
        "\t\t\t\t);",
        "\t\t\t\tMARKETING_VERSION = 1.0;",
        "\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.trafficlens.app;",
        "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";",
        "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;",
        "\t\t\t\tSWIFT_VERSION = 6.0;",
    ]

    lines.append(f"\t\t{target_debug_id} /* Debug */ = {{")
    lines.append("\t\t\tisa = XCBuildConfiguration;")
    lines.append("\t\t\tbuildSettings = {")
    lines.extend(target_settings)
    lines.append("\t\t\t};")
    lines.append("\t\t\tname = Debug;")
    lines.append("\t\t};")

    lines.append(f"\t\t{target_release_id} /* Release */ = {{")
    lines.append("\t\t\tisa = XCBuildConfiguration;")
    lines.append("\t\t\tbuildSettings = {")
    lines.extend(target_settings)
    lines.append("\t\t\t};")
    lines.append("\t\t\tname = Release;")
    lines.append("\t\t};")

    unit_test_settings = [
        "\t\t\t\tBUNDLE_LOADER = \"$(TEST_HOST)\";",
        "\t\t\t\tCODE_SIGN_IDENTITY = \"-\";",
        "\t\t\t\tCODE_SIGN_STYLE = Manual;",
        "\t\t\t\tCURRENT_PROJECT_VERSION = 1;",
        "\t\t\t\tDEVELOPMENT_TEAM = \"\";",
        "\t\t\t\tGENERATE_INFOPLIST_FILE = YES;",
        "\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;",
        "\t\t\t\tMARKETING_VERSION = 1.0;",
        "\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.trafficlens.app.tests;",
        "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";",
        "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;",
        "\t\t\t\tSWIFT_VERSION = 6.0;",
        "\t\t\t\tTEST_HOST = \"$(BUILT_PRODUCTS_DIR)/TrafficLens.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/TrafficLens\";",
    ]
    ui_test_settings = [
        "\t\t\t\tCODE_SIGN_IDENTITY = \"-\";",
        "\t\t\t\tCODE_SIGN_STYLE = Manual;",
        "\t\t\t\tCURRENT_PROJECT_VERSION = 1;",
        "\t\t\t\tDEVELOPMENT_TEAM = \"\";",
        "\t\t\t\tGENERATE_INFOPLIST_FILE = YES;",
        "\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 14.0;",
        "\t\t\t\tMARKETING_VERSION = 1.0;",
        "\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.trafficlens.app.uitests;",
        "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";",
        "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;",
        "\t\t\t\tSWIFT_VERSION = 6.0;",
        "\t\t\t\tTEST_TARGET_NAME = TrafficLens;",
    ]
    for debug_id, release_id, settings in (
        (unit_debug_id, unit_release_id, unit_test_settings),
        (ui_debug_id, ui_release_id, ui_test_settings),
    ):
        for config_id, config_name in ((debug_id, "Debug"), (release_id, "Release")):
            lines.append(f"\t\t{config_id} /* {config_name} */ = {{")
            lines.append("\t\t\tisa = XCBuildConfiguration;")
            lines.append("\t\t\tbuildSettings = {")
            lines.extend(settings)
            lines.append("\t\t\t};")
            lines.append(f"\t\t\tname = {config_name};")
            lines.append("\t\t};")
    lines.append("/* End XCBuildConfiguration section */")
    lines.append("")

    # XCConfigurationList
    lines.append("/* Begin XCConfigurationList section */")
    lines.append(f"\t\t{project_config_list_id} /* Build configuration list for PBXProject \"TrafficLens\" */ = {{")
    lines.append("\t\t\tisa = XCConfigurationList;")
    lines.append("\t\t\tbuildConfigurations = (")
    lines.append(f"\t\t\t\t{project_debug_id} /* Debug */,")
    lines.append(f"\t\t\t\t{project_release_id} /* Release */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    lines.append("\t\t\tdefaultConfigurationName = Release;")
    lines.append("\t\t};")
    lines.append(f"\t\t{target_config_list_id} /* Build configuration list for PBXNativeTarget \"TrafficLens\" */ = {{")
    lines.append("\t\t\tisa = XCConfigurationList;")
    lines.append("\t\t\tbuildConfigurations = (")
    lines.append(f"\t\t\t\t{target_debug_id} /* Debug */,")
    lines.append(f"\t\t\t\t{target_release_id} /* Release */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    lines.append("\t\t\tdefaultConfigurationName = Release;")
    lines.append("\t\t};")
    for config_list_id, target_name, debug_id, release_id in (
        (unit_config_list_id, "TrafficLensTests", unit_debug_id, unit_release_id),
        (ui_config_list_id, "TrafficLensUITests", ui_debug_id, ui_release_id),
    ):
        lines.append(f"\t\t{config_list_id} /* Build configuration list for PBXNativeTarget \"{target_name}\" */ = {{")
        lines.append("\t\t\tisa = XCConfigurationList;")
        lines.append("\t\t\tbuildConfigurations = (")
        lines.append(f"\t\t\t\t{debug_id} /* Debug */,")
        lines.append(f"\t\t\t\t{release_id} /* Release */,")
        lines.append("\t\t\t);")
        lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
        lines.append("\t\t\tdefaultConfigurationName = Release;")
        lines.append("\t\t};")
    lines.append("/* End XCConfigurationList section */")
    lines.append("")

    # XCLocalSwiftPackageReference
    lines.append("/* Begin XCLocalSwiftPackageReference section */")
    lines.append(f"\t\t{package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */ = {{")
    lines.append("\t\t\tisa = XCLocalSwiftPackageReference;")
    lines.append("\t\t\trelativePath = Packages/TrafficLensKit;")
    lines.append("\t\t};")
    lines.append("/* End XCLocalSwiftPackageReference section */")
    lines.append("")

    # XCSwiftPackageProductDependency
    lines.append("/* Begin XCSwiftPackageProductDependency section */")
    lines.append(f"\t\t{flowstore_product_id} /* FlowStore */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = FlowStore;")
    lines.append("\t\t};")
    lines.append(f"\t\t{proxycore_product_id} /* ProxyCore */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = ProxyCore;")
    lines.append("\t\t};")
    lines.append(f"\t\t{certificatekit_product_id} /* CertificateKit */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = CertificateKit;")
    lines.append("\t\t};")
    lines.append(f"\t\t{simulatorkit_product_id} /* SimulatorKit */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = SimulatorKit;")
    lines.append("\t\t};")
    lines.append(f"\t\t{requestsender_product_id} /* RequestSender */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = RequestSender;")
    lines.append("\t\t};")
    lines.append(f"\t\t{ruleengine_product_id} /* RuleEngine */ = {{")
    lines.append("\t\t\tisa = XCSwiftPackageProductDependency;")
    lines.append(f"\t\t\tpackage = {package_ref_id} /* XCLocalSwiftPackageReference \"Packages/TrafficLensKit\" */;")
    lines.append("\t\t\tproductName = RuleEngine;")
    lines.append("\t\t};")
    lines.append("/* End XCSwiftPackageProductDependency section */")
    lines.append("")

    lines.append("\t};")
    lines.append(f"\trootObject = {project_id} /* Project object */;")
    lines.append("}")

    with open(PBXPROJ, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")

    # Shared scheme so xcodebuild -scheme TrafficLens works without opening Xcode.
    scheme_dir = os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)
    scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "2700"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target_id}"
               BuildableName = "TrafficLens.app"
               BlueprintName = "TrafficLens"
               ReferencedContainer = "container:TrafficLens.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{unit_target_id}"
               BuildableName = "TrafficLensTests.xctest"
               BlueprintName = "TrafficLensTests"
               ReferencedContainer = "container:TrafficLens.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{ui_target_id}"
               BuildableName = "TrafficLensUITests.xctest"
               BlueprintName = "TrafficLensUITests"
               ReferencedContainer = "container:TrafficLens.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      codeCoverageEnabled = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{unit_target_id}"
               BuildableName = "TrafficLensTests.xctest"
               BlueprintName = "TrafficLensTests"
               ReferencedContainer = "container:TrafficLens.xcodeproj">
            </BuildableReference>
         </TestableReference>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{ui_target_id}"
               BuildableName = "TrafficLensUITests.xctest"
               BlueprintName = "TrafficLensUITests"
               ReferencedContainer = "container:TrafficLens.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "TrafficLens.app"
            BlueprintName = "TrafficLens"
            ReferencedContainer = "container:TrafficLens.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "TrafficLens.app"
            BlueprintName = "TrafficLens"
            ReferencedContainer = "container:TrafficLens.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    with open(os.path.join(scheme_dir, "TrafficLens.xcscheme"), "w", encoding="utf-8") as handle:
        handle.write(scheme)

    print(f"Wrote {PBXPROJ}")


if __name__ == "__main__":
    main()
