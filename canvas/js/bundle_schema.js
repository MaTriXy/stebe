// Generated from stebe_build_artifacts.proto by blood run stebe.viewer_codegen.main.

const NavigationTransitionKind = []
NavigationTransitionKind[0] = 'NAVIGATION_TRANSITION_KIND_UNSPECIFIED'
NavigationTransitionKind[1] = 'NAVIGATION_TRANSITION_KIND_PUSH'
NavigationTransitionKind[2] = 'NAVIGATION_TRANSITION_KIND_REPLACE'
NavigationTransitionKind[3] = 'NAVIGATION_TRANSITION_KIND_SHEET'
NavigationTransitionKind[4] = 'NAVIGATION_TRANSITION_KIND_POPOVER'
NavigationTransitionKind[5] = 'NAVIGATION_TRANSITION_KIND_DISMISS'
NavigationTransitionKind[6] = 'NAVIGATION_TRANSITION_KIND_TAB_SWITCH'
NavigationTransitionKind[7] = 'NAVIGATION_TRANSITION_KIND_WITHIN_SCREEN_STATE_CHANGE'

const GraphCoverageStatus = []
GraphCoverageStatus[0] = 'GRAPH_COVERAGE_STATUS_UNSPECIFIED'
GraphCoverageStatus[1] = 'GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE'
GraphCoverageStatus[2] = 'GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED'
GraphCoverageStatus[3] = 'GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT'
GraphCoverageStatus[4] = 'GRAPH_COVERAGE_STATUS_UNVERIFIED'

const ElementVisualOrigin = []
ElementVisualOrigin[0] = 'ELEMENT_VISUAL_ORIGIN_UNSPECIFIED'
ElementVisualOrigin[1] = 'ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL'
ElementVisualOrigin[2] = 'ELEMENT_VISUAL_ORIGIN_DESIGN_SYSTEM_LAYOUT'
ElementVisualOrigin[3] = 'ELEMENT_VISUAL_ORIGIN_REUSABLE_PRODUCT_COMPONENT'
ElementVisualOrigin[4] = 'ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION'
ElementVisualOrigin[5] = 'ELEMENT_VISUAL_ORIGIN_UNAPPROVED_CUSTOM_CHROME'

const ElementTextSourceKind = []
ElementTextSourceKind[0] = 'ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED'
ElementTextSourceKind[1] = 'ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY'
ElementTextSourceKind[2] = 'ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA'
ElementTextSourceKind[3] = 'ELEMENT_TEXT_SOURCE_KIND_SYSTEM_LABEL'

const AuditSeverity = []
AuditSeverity[0] = 'AUDIT_SEVERITY_UNSPECIFIED'
AuditSeverity[1] = 'AUDIT_SEVERITY_WARNING'
AuditSeverity[2] = 'AUDIT_SEVERITY_ERROR'

const MeasurementCoverageStatus = []
MeasurementCoverageStatus[0] = 'MEASUREMENT_COVERAGE_STATUS_UNSPECIFIED'
MeasurementCoverageStatus[1] = 'MEASUREMENT_COVERAGE_STATUS_COMPLETE'
MeasurementCoverageStatus[2] = 'MEASUREMENT_COVERAGE_STATUS_INCOMPLETE'
MeasurementCoverageStatus[3] = 'MEASUREMENT_COVERAGE_STATUS_BLIND'

export const SourceCodeLocation = {
  1: ['relativeFilePath', 'string'],
  2: ['startLine', 'uint32'],
  3: ['startColumn', 'uint32'],
  4: ['endLine', 'uint32'],
  5: ['endColumn', 'uint32'],
}

export const RectPoints = {
  1: ['x', 'double'],
  2: ['y', 'double'],
  3: ['width', 'double'],
  4: ['height', 'double'],
}

export const EdgeInsetsPoints = {
  1: ['top', 'double'],
  2: ['leading', 'double'],
  3: ['bottom', 'double'],
  4: ['trailing', 'double'],
}

export const DeviceHardwareProfile = {
  1: ['profileId', 'string'],
  2: ['displayName', 'string'],
  3: ['logicalWidthPt', 'double'],
  4: ['logicalHeightPt', 'double'],
  5: ['pixelScale', 'double'],
  6: ['cornerRadiusPt', 'double'],
  7: ['safeAreaInsetsPt', EdgeInsetsPoints],
  8: ['topCutoutKind', 'string'],
}

export const DynamicTypePreset = {
  1: ['presetId', 'string'],
  2: ['displayName', 'string'],
}

export const ApplicationRegion = {
  1: ['regionId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['regionKind', 'string'],
  4: ['rootScreenSiteIds', 'string', true],
}

export const UnverifiedInteractionSite = {
  1: ['unverifiedId', 'string'],
  2: ['screenSiteId', 'string'],
  3: ['stateId', 'string'],
  4: ['unverifiedKind', 'string'],
  5: ['controlLabel', 'string'],
  6: ['reason', 'string'],
  7: ['sourceLocation', SourceCodeLocation],
  8: ['framePt', RectPoints],
}

export const StackedScreenState = {
  1: ['stateId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['stateGroup', 'string'],
  4: ['isDefaultState', 'bool'],
  5: ['callerScreenSiteId', 'string'],
  6: ['scenarioId', 'string'],
  7: ['modelStateSummary', 'string'],
  8: ['behaviouralHash', 'string'],
  9: ['visualGroupKey', 'string'],
  10: ['hasSameVisualDifferentNextAction', 'bool'],
  11: ['distinctNextActionDescriptions', 'string', true],
}

export const ScreenSiteDefinition = {
  1: ['screenSiteId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['regionId', 'string'],
  4: ['swiftTypeName', 'string'],
  5: ['presentationKind', 'string'],
  6: ['sourceLocation', SourceCodeLocation],
  7: ['callerScreenSiteIds', 'string', true],
  8: ['participatingFlowIds', 'string', true],
  9: ['stackedStates', StackedScreenState, true],
  10: ['usedComponentNames', 'string', true],
  11: ['usedCopySymbols', 'string', true],
  12: ['usedDesignTokenNames', 'string', true],
  13: ['coverageStatus', GraphCoverageStatus],
  14: ['unverifiedSites', UnverifiedInteractionSite, true],
  15: ['unresolvedSymbolReferences', 'string', true],
}

export const NavigationTransitionEdge = {
  1: ['edgeId', 'string'],
  2: ['sourceScreenSiteId', 'string'],
  3: ['sourceStateId', 'string'],
  4: ['triggerNodeId', 'string'],
  5: ['triggerFramePt', RectPoints],
  6: ['targetScreenSiteId', 'string'],
  7: ['targetStateId', 'string'],
  8: ['actionName', 'string'],
  9: ['humanLabel', 'string'],
  10: ['transitionKind', NavigationTransitionKind],
  11: ['modelDeltaSummary', 'string'],
  12: ['requiresScroll', 'bool'],
  13: ['isCycleBackEdge', 'bool'],
  14: ['flowIds', 'string', true],
  15: ['coverageStatus', GraphCoverageStatus],
  16: ['verificationSource', 'string'],
  17: ['foldedHomogeneousItemCount', 'uint32'],
  18: ['scenarioId', 'string'],
  19: ['unavailableInSample', 'bool'],
}

export const ViewBranchCoverageRecord = {
  1: ['branchId', 'string'],
  2: ['enclosingViewType', 'string'],
  3: ['branchKind', 'string'],
  4: ['conditionSummary', 'string'],
  5: ['executedAtRuntime', 'bool'],
  6: ['sourceLocation', SourceCodeLocation],
}

export const NamedUserFlow = {
  1: ['flowId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['entryScreenSiteId', 'string'],
  4: ['orderedScreenSiteIds', 'string', true],
  5: ['edgeIds', 'string', true],
  6: ['coverageStatus', GraphCoverageStatus],
}

export const ReusableComponentUsageRecord = {
  1: ['componentName', 'string'],
  2: ['definitionLocation', SourceCodeLocation],
  3: ['isSharedAcrossScreens', 'bool'],
  4: ['usedInScreenSiteIds', 'string', true],
  5: ['usedInFlowIds', 'string', true],
  6: ['childComponentNames', 'string', true],
  7: ['usedCopySymbols', 'string', true],
  8: ['usedDesignTokenNames', 'string', true],
  9: ['unresolvedSymbolReferences', 'string', true],
}

export const CopySymbolUsageRecord = {
  1: ['copySymbol', 'string'],
  2: ['previewText', 'string'],
  3: ['definitionLocation', SourceCodeLocation],
  4: ['usedInComponentNames', 'string', true],
  5: ['usedInScreenSiteIds', 'string', true],
  6: ['usedInFlowIds', 'string', true],
}

export const DesignTokenDeclaration = {
  1: ['tokenAxis', 'string'],
  2: ['tokenName', 'string'],
  3: ['sourceLocation', SourceCodeLocation],
  4: ['usedInComponentNames', 'string', true],
  5: ['usedInScreenSiteIds', 'string', true],
  6: ['usedInFlowIds', 'string', true],
}

export const RenderedElementBox = {
  1: ['nodeId', 'string'],
  2: ['parentNodeId', 'string'],
  3: ['framePt', RectPoints],
  4: ['swiftComponentName', 'string'],
  5: ['visualOrigin', ElementVisualOrigin],
  6: ['textSourceKind', ElementTextSourceKind],
  7: ['copyKey', 'string'],
  8: ['renderedText', 'string'],
  9: ['intrinsicTextWidthPt', 'double'],
  10: ['isTextTruncated', 'bool'],
  11: ['cornerRadiusPt', 'double'],
  12: ['fontSizePt', 'double'],
  13: ['isInteractive', 'bool'],
  14: ['horizontalAlignmentMode', 'string'],
  15: ['designTokenNames', 'string', true],
  16: ['sourceLocation', SourceCodeLocation],
  17: ['isClipped', 'bool'],
  18: ['componentInstanceId', 'string'],
  19: ['controlId', 'string'],
  20: ['scrollStepIndex', 'uint32'],
  21: ['recordId', 'string'],
}

export const ComponentInstanceBounds = {
  1: ['instanceId', 'string'],
  2: ['componentName', 'string'],
  3: ['recordId', 'string'],
  4: ['framePt', RectPoints],
  5: ['scrollStepIndex', 'uint32'],
}

export const ScrollOffsetFrame = {
  1: ['stepIndex', 'uint32'],
  2: ['offsetYPt', 'double'],
  3: ['framePngPath', 'string'],
  4: ['pinnedTopPt', RectPoints],
  5: ['pinnedTopPngPath', 'string'],
  6: ['pinnedInstanceId', 'string'],
}

export const ScrollRegionCapture = {
  1: ['scrollId', 'string'],
  2: ['viewportFramePt', RectPoints],
  3: ['contentWidthPt', 'double'],
  4: ['contentHeightPt', 'double'],
  5: ['maxOffsetYPt', 'double'],
  6: ['contentInsetsPt', EdgeInsetsPoints],
  7: ['offsetFrames', ScrollOffsetFrame, true],
  8: ['fullContentPngPath', 'string'],
  9: ['pinnedBottomPt', RectPoints],
}

export const RenderedScreenElementBoxes = {
  1: ['screenSiteId', 'string'],
  2: ['stateId', 'string'],
  3: ['deviceProfileId', 'string'],
  4: ['appearance', 'string'],
  5: ['dynamicTypeSize', 'string'],
  6: ['scenarioId', 'string'],
  7: ['logicalWidthPt', 'double'],
  8: ['logicalHeightPt', 'double'],
  9: ['elements', RenderedElementBox, true],
  10: ['componentInstances', ComponentInstanceBounds, true],
  11: ['scrollRegions', ScrollRegionCapture, true],
  12: ['fixedChromeRectsPt', RectPoints, true],
  13: ['textLayoutCaptured', 'bool'],
  14: ['expectedTextCount', 'uint32'],
  15: ['observedTextCount', 'uint32'],
}

export const ScreenGeometryIndex = {
  1: ['screens', RenderedScreenElementBoxes, true],
}

export const RenderedScreenFragmentRef = {
  1: ['screenSiteId', 'string'],
  2: ['stateId', 'string'],
  3: ['deviceProfileId', 'string'],
  4: ['appearance', 'string'],
  5: ['dynamicTypeSize', 'string'],
  6: ['scenarioId', 'string'],
  7: ['fragmentHtmlPath', 'string'],
  8: ['elementBoxesPbPath', 'string'],
  9: ['browserPngPath', 'string'],
  10: ['referencePngPath', 'string'],
  11: ['contentHash', 'string'],
  12: ['contentDiffPct', 'double'],
  13: ['thumbnailPngPath', 'string'],
  14: ['geometryIndexPbPath', 'string'],
}

export const SampleDataScenarioSummary = {
  1: ['scenarioId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['description', 'string'],
  4: ['pinnedClockIso8601', 'string'],
}

export const SampleDataScenarioManifest = {
  1: ['schemaVersion', 'uint32'],
  2: ['defaultScenarioId', 'string'],
  3: ['scenarios', SampleDataScenarioSummary, true],
}

export const JourneyStepCaptureRef = {
  1: ['appearance', 'string'],
  2: ['renderedPngPath', 'string'],
  3: ['elementBoxesPbPath', 'string'],
  4: ['thumbnailPngPath', 'string'],
  5: ['screenSiteId', 'string'],
}

export const JourneyCheckpoint = {
  1: ['key', 'string'],
  2: ['title', 'string'],
}

export const CompiledJourneyStepRecord = {
  1: ['screenSiteId', 'string'],
  2: ['stateId', 'string'],
  3: ['actionName', 'string'],
  4: ['humanLabel', 'string'],
  5: ['controlId', 'string'],
  6: ['targetScreenSiteId', 'string'],
  7: ['targetStateId', 'string'],
  8: ['renderedPngPath', 'string'],
  9: ['stateSummary', 'string'],
  10: ['captures', JourneyStepCaptureRef, true],
  11: ['delayMs', 'uint32'],
  12: ['recordId', 'string'],
  13: ['interaction', 'string'],
  14: ['verifiedConditions', 'string', true],
  15: ['alternativeControlIds', 'string', true],
  16: ['checkpoint', JourneyCheckpoint],
}

export const CompiledJourneyRecord = {
  1: ['journeyId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['worldName', 'string'],
  4: ['startScreenSiteId', 'string'],
  5: ['steps', CompiledJourneyStepRecord, true],
  6: ['startRenderedPngPath', 'string'],
  7: ['startCaptures', JourneyStepCaptureRef, true],
  8: ['isTest', 'bool'],
  9: ['initialConditions', 'string', true],
  10: ['initialCheckpoint', JourneyCheckpoint],
}

export const AlignmentRail = {
  1: ['xPt', 'double'],
  2: ['memberCount', 'uint32'],
  3: ['minYPt', 'double'],
  4: ['maxYPt', 'double'],
  5: ['memberNodeIds', 'string', true],
}

export const OpticalAuditFinding = {
  1: ['findingId', 'string'],
  2: ['severity', AuditSeverity],
  3: ['code', 'string'],
  4: ['framePt', RectPoints],
  5: ['affectedNodeId', 'string'],
  6: ['affectedComponentName', 'string'],
  7: ['summary', 'string'],
  8: ['measuredValue', 'string'],
  9: ['expectedValue', 'string'],
  10: ['suggestedFix', 'string'],
  11: ['scrollStepIndex', 'uint32'],
  12: ['controlId', 'string'],
  13: ['humanLabel', 'string'],
}

export const ScreenLayoutAudit = {
  1: ['screenSiteId', 'string'],
  2: ['stateId', 'string'],
  3: ['deviceProfileId', 'string'],
  4: ['appearance', 'string'],
  5: ['dynamicTypeSize', 'string'],
  6: ['scenarioId', 'string'],
  7: ['coverageStatus', MeasurementCoverageStatus],
  8: ['coverageNote', 'string'],
  9: ['rails', AlignmentRail, true],
  10: ['findings', OpticalAuditFinding, true],
}

export const LayoutAuditReport = {
  1: ['schemaVersion', 'uint32'],
  2: ['buildId', 'string'],
  3: ['totalScreens', 'uint32'],
  4: ['errorCount', 'uint32'],
  5: ['warningCount', 'uint32'],
  6: ['incompleteCount', 'uint32'],
  7: ['screens', ScreenLayoutAudit, true],
}

export const PresentationWarning = {
  1: ['code', 'string'],
  2: ['title', 'string'],
  3: ['detail', 'string'],
  4: ['suggestedFix', 'string'],
  5: ['sourceLocation', SourceCodeLocation],
}

export const TaskResult = {
  1: ['name', 'string'],
  2: ['world', 'string'],
  3: ['answers', 'uint32'],
  4: ['interruptions', 'uint32'],
  5: ['completed', 'uint32'],
  6: ['failure', 'string'],
  7: ['requirement', 'string'],
}

export const ComparedStep = {
  1: ['before', CompiledJourneyStepRecord],
  2: ['after', CompiledJourneyStepRecord],
  3: ['difference', 'string'],
}

export const ComparedPath = {
  1: ['name', 'string'],
  2: ['title', 'string'],
  3: ['world', 'string'],
  4: ['kind', 'string'],
  5: ['steps', ComparedStep, true],
  7: ['beforeSummary', 'string'],
  8: ['afterSummary', 'string'],
  9: ['reason', 'string'],
}

export const BuildComparison = {
  1: ['beforeId', 'string'],
  2: ['beforeBackend', 'string'],
  3: ['inputs', 'string'],
  4: ['previousTasks', TaskResult, true],
  5: ['paths', ComparedPath, true],
  6: ['changes', 'string', true],
}

export const ApplicationScreenGraph = {
  1: ['schemaVersion', 'uint32'],
  2: ['appIdentifier', 'string'],
  3: ['appDisplayName', 'string'],
  4: ['buildId', 'string'],
  5: ['sourceTreeHash', 'string'],
  6: ['builtAtUnixMs', 'int64'],
  7: ['renderBackend', 'string'],
  8: ['overallCoverageStatus', GraphCoverageStatus],
  9: ['allScreensContactSheetPath', 'string'],
  10: ['deviceProfiles', DeviceHardwareProfile, true],
  11: ['dynamicTypePresets', DynamicTypePreset, true],
  12: ['regions', ApplicationRegion, true],
  13: ['screenSites', ScreenSiteDefinition, true],
  14: ['transitionEdges', NavigationTransitionEdge, true],
  15: ['namedFlows', NamedUserFlow, true],
  16: ['reusableComponents', ReusableComponentUsageRecord, true],
  17: ['copySymbols', CopySymbolUsageRecord, true],
  18: ['designTokens', DesignTokenDeclaration, true],
  19: ['availableScenarioIds', 'string', true],
  20: ['renderedFragments', RenderedScreenFragmentRef, true],
  21: ['unverifiedSites', UnverifiedInteractionSite, true],
  22: ['lockedAppearance', 'string'],
  23: ['totalViewBranchCount', 'uint32'],
  24: ['executedViewBranchCount', 'uint32'],
  25: ['viewBranches', ViewBranchCoverageRecord, true],
  26: ['journeys', CompiledJourneyRecord, true],
  27: ['layoutAuditPbPath', 'string'],
  28: ['entryScreenSiteId', 'string'],
  29: ['presentationWarnings', PresentationWarning, true],
  30: ['tasks', TaskResult, true],
  31: ['sampleHash', 'string'],
  32: ['comparison', BuildComparison],
  33: ['requirements', 'string', true],
  34: ['selections', 'string', true],
}
