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

APP_SOURCES = [
    "TrafficLensApp.swift",
    "AppModel.swift",
    "Support/Formatters.swift",
    "Support/CurlGenerator.swift",
    "Support/RawMessage.swift",
    "Views/MainWindow.swift",
    "Views/FlowTableView.swift",
    "Views/FlowTableController.swift",
    "Views/SourceListView.swift",
    "Views/FilterBar.swift",
    "Views/InspectorView.swift",
    "Views/BodyViewer.swift",
    "Views/TextViewRepresentable.swift",
    "Views/StatusBar.swift",
    "Views/PortErrorSheet.swift",
    "Views/InspectorWindow.swift",
    "Views/CertificateWindow.swift",
    "Views/SSLProxyingWindow.swift",
    "Views/SimulatorWindow.swift",
    "Views/EditRepeatWindow.swift",
    "Views/RulesWindow.swift",
    "CertificateExportFormat.swift",
    "InspectorLayout.swift",
    "SourceGroup.swift",
    "FlowTableChange.swift",
    "AppDelegate.swift",
    "TrafficLensCommands.swift",
    "Views/BodyFormat.swift",
    "Views/BodyMode.swift",
    "Views/JSONPrettyPrinter.swift",
    "Views/XMLPrettyPrinter.swift",
    "Views/HexDump.swift",
    "Views/JSONNode.swift",
    "Views/JSONTreeView.swift",
    "Views/FormDataView.swift",
    "Views/MultipartPart.swift",
    "Views/MultipartParser.swift",
    "Views/MultipartView.swift",
    "Views/CertificateTab.swift",
    "Views/EditableHeader.swift",
    "Views/EditableQueryItem.swift",
    "Views/EditorTab.swift",
    "Views/EditRepeatEditor.swift",
    "Views/RequestTab.swift",
    "Views/ResponseTab.swift",
    "Views/FlowInspector.swift",
    "Views/FlowHeaderView.swift",
    "Views/RequestPane.swift",
    "Views/ResponsePane.swift",
    "Views/TabBar.swift",
    "Views/HeaderListView.swift",
    "Views/QueryListView.swift",
    "Views/CookieListView.swift",
    "Views/AuthView.swift",
    "Views/SummaryView.swift",
    "Views/MainToolbar.swift",
    "Views/ToolbarButton.swift",
    "Views/InspectorDivider.swift",
    "Views/FlowListPane.swift",
    "Views/KeychainAccessBanner.swift",
    "Views/SavedAPICallsView.swift",
    "Views/RuleTab.swift",
    "Views/CertificateHeaderView.swift",
    "Views/CertificateStatusBadge.swift",
    "Views/CertificateInfoRow.swift",
    "Views/CertificateAutomaticTab.swift",
    "Views/CertificateManualTab.swift",
    "Views/CertificateStepRow.swift",
    "Views/CertificateFooterView.swift",
    "Views/SimulatorStepHeader.swift",
    "Views/SimulatorTrustStep.swift",
    "Views/SimulatorDeviceRow.swift",
    "Views/SimulatorPrepareStep.swift",
    "Views/SimulatorRebootStep.swift",
    "Views/SimulatorManualFallback.swift",
    "Views/SimulatorFooterView.swift",
    "Views/SavedCallInspector.swift",
    "Views/RulesEditorModel.swift",
    "Views/RulesHeaderView.swift",
    "Views/RulesListView.swift",
    "Views/RulesListRow.swift",
    "Views/RulesEditorPane.swift",
    "Views/RulesWarningBanner.swift",
    "Views/RulesSSLWarningBanner.swift",
    "Views/RulesNameSection.swift",
    "Views/RulesMatchSection.swift",
    "Views/RulesDelaySection.swift",
    "Views/RulesFooterView.swift",
    "Views/RulesResponseSection.swift",
    "Views/RulesSourceControls.swift",
    "Views/EditRepeatRequestEditor.swift",
    "Views/EditRepeatFooter.swift",
    "Views/EditRepeatParamsEditor.swift",
    "Views/EditRepeatQuerySection.swift",
    "Views/EditRepeatHeadersSection.swift",
    "Views/EditRepeatBodySection.swift",
    "Views/EditRepeatResponsePane.swift",
    "Views/EditRepeatResponseContent.swift",
    "Views/BodyViewerToolbar.swift",
    "Views/BodyText.swift",
    "Views/BodyViewerContent.swift",
    "Views/BodyImageView.swift",
    "Views/InspectorRow.swift",
    "Views/InspectorSection.swift",
    "Views/RulesWindowContent.swift",
]

RESOURCES = ["Assets.xcassets"]
OTHER_FILES = ["Info.plist", "TrafficLens.entitlements"]

_counter = 0


def uid(key: str) -> str:
    """Deterministic 24-character hex identifier."""
    digest = hashlib.sha1(key.encode("utf-8")).hexdigest().upper()
    return digest[:24]


def build_file_id(path: str) -> str:
    return uid("buildfile:" + path)


def file_ref_id(path: str) -> str:
    return uid("fileref:" + path)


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
    lines.append(
        f"\t\t{product_ref_id} /* TrafficLens.app */ = "
        f"{{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; "
        f"path = TrafficLens.app; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    lines.append("/* End PBXFileReference section */")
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
    lines.append("/* End PBXFrameworksBuildPhase section */")
    lines.append("")

    # PBXGroup
    lines.append("/* Begin PBXGroup section */")
    lines.append(f"\t\t{main_group_id} = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{app_group_id} /* TrafficLens */,")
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
        if path.startswith("Views/"):
            name = os.path.basename(path)
            lines.append(f"\t\t\t\t{file_ref_id(path)} /* {name} */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Views;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")

    lines.append(f"\t\t{products_group_id} /* Products */ = {{")
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f"\t\t\t\t{product_ref_id} /* TrafficLens.app */,")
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
    lines.append("/* End PBXSourcesBuildPhase section */")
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
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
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
