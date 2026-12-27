// Wire fields from stebe_build_artifacts.proto. Keys are field numbers, lists are repeated.
const NavigationTransitionKind = [
  "NAVIGATION_TRANSITION_KIND_UNSPECIFIED",
  "NAVIGATION_TRANSITION_KIND_PUSH",
  "NAVIGATION_TRANSITION_KIND_REPLACE",
  "NAVIGATION_TRANSITION_KIND_SHEET",
  "NAVIGATION_TRANSITION_KIND_POPOVER",
  "NAVIGATION_TRANSITION_KIND_DISMISS",
  "NAVIGATION_TRANSITION_KIND_TAB_SWITCH",
  "NAVIGATION_TRANSITION_KIND_WITHIN_SCREEN_STATE_CHANGE",
]
const GraphCoverageStatus = [
  "GRAPH_COVERAGE_STATUS_UNSPECIFIED",
  "GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE",
  "GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED",
  "GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT",
  "GRAPH_COVERAGE_STATUS_UNVERIFIED",
]
const ElementVisualOrigin = [
  "ELEMENT_VISUAL_ORIGIN_UNSPECIFIED",
  "ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL",
  "ELEMENT_VISUAL_ORIGIN_DESIGN_SYSTEM_LAYOUT",
  "ELEMENT_VISUAL_ORIGIN_REUSABLE_PRODUCT_COMPONENT",
  "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION",
  "ELEMENT_VISUAL_ORIGIN_UNAPPROVED_CUSTOM_CHROME",
]
const ElementTextSourceKind = [
  "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED",
  "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY",
  "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA",
  "ELEMENT_TEXT_SOURCE_KIND_SYSTEM_LABEL",
]
const AuditSeverity = [
  "AUDIT_SEVERITY_UNSPECIFIED",
  "AUDIT_SEVERITY_WARNING",
  "AUDIT_SEVERITY_ERROR",
]
const MeasurementCoverageStatus = [
  "MEASUREMENT_COVERAGE_STATUS_UNSPECIFIED",
  "MEASUREMENT_COVERAGE_STATUS_COMPLETE",
  "MEASUREMENT_COVERAGE_STATUS_INCOMPLETE",
  "MEASUREMENT_COVERAGE_STATUS_BLIND",
]

const SourceCodeLocation = {
  1: ['relativeFilePath', 'string'],
  2: ['startLine', 'uint32'],
  3: ['startColumn', 'uint32'],
  4: ['endLine', 'uint32'],
  5: ['endColumn', 'uint32'],
}

const RectPoints = {
  1: ['x', 'double'],
  2: ['y', 'double'],
  3: ['width', 'double'],
  4: ['height', 'double'],
}

const EdgeInsetsPoints = {
  1: ['top', 'double'],
  2: ['leading', 'double'],
  3: ['bottom', 'double'],
  4: ['trailing', 'double'],
}

const DeviceHardwareProfile = {
  1: ['profileId', 'string'],
  2: ['displayName', 'string'],
  3: ['logicalWidthPt', 'double'],
  4: ['logicalHeightPt', 'double'],
  5: ['pixelScale', 'double'],
  6: ['cornerRadiusPt', 'double'],
  7: ['safeAreaInsetsPt', EdgeInsetsPoints],
  8: ['topCutoutKind', 'string'],
}

const DynamicTypePreset = {
  1: ['presetId', 'string'],
  2: ['displayName', 'string'],
}

const ApplicationRegion = {
  1: ['regionId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['regionKind', 'string'],
  4: ['rootScreenSiteIds', 'string', true],
}

const UnverifiedInteractionSite = {
  1: ['unverifiedId', 'string'],
  2: ['screenSiteId', 'string'],
  3: ['stateId', 'string'],
  4: ['unverifiedKind', 'string'],
  5: ['controlLabel', 'string'],
  6: ['reason', 'string'],
  7: ['sourceLocation', SourceCodeLocation],
  8: ['framePt', RectPoints],
}

const StackedScreenState = {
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

const ScreenSiteDefinition = {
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

const NavigationTransitionEdge = {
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

const ViewBranchCoverageRecord = {
  1: ['branchId', 'string'],
  2: ['enclosingViewType', 'string'],
  3: ['branchKind', 'string'],
  4: ['conditionSummary', 'string'],
  5: ['executedAtRuntime', 'bool'],
  6: ['sourceLocation', SourceCodeLocation],
}

const NamedUserFlow = {
  1: ['flowId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['entryScreenSiteId', 'string'],
  4: ['orderedScreenSiteIds', 'string', true],
  5: ['edgeIds', 'string', true],
  6: ['coverageStatus', GraphCoverageStatus],
}

const ReusableComponentUsageRecord = {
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

const CopySymbolUsageRecord = {
  1: ['copySymbol', 'string'],
  2: ['previewText', 'string'],
  3: ['definitionLocation', SourceCodeLocation],
  4: ['usedInComponentNames', 'string', true],
  5: ['usedInScreenSiteIds', 'string', true],
  6: ['usedInFlowIds', 'string', true],
}

const DesignTokenDeclaration = {
  1: ['tokenAxis', 'string'],
  2: ['tokenName', 'string'],
  3: ['sourceLocation', SourceCodeLocation],
  4: ['usedInComponentNames', 'string', true],
  5: ['usedInScreenSiteIds', 'string', true],
  6: ['usedInFlowIds', 'string', true],
}

const RenderedElementBox = {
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
}

const ComponentInstanceBounds = {
  1: ['instanceId', 'string'],
  2: ['componentName', 'string'],
  3: ['recordId', 'string'],
  4: ['framePt', RectPoints],
  5: ['scrollStepIndex', 'uint32'],
}

const ScrollOffsetFrame = {
  1: ['stepIndex', 'uint32'],
  2: ['offsetYPt', 'double'],
  3: ['framePngPath', 'string'],
}

const ScrollRegionCapture = {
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

const RenderedScreenElementBoxes = {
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

const RenderedScreenFragmentRef = {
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

const SampleDataScenarioSummary = {
  1: ['scenarioId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['description', 'string'],
  4: ['pinnedClockIso8601', 'string'],
}

const SampleDataScenarioManifest = {
  1: ['schemaVersion', 'uint32'],
  2: ['defaultScenarioId', 'string'],
  3: ['scenarios', SampleDataScenarioSummary, true],
}

const JourneyStepCaptureRef = {
  1: ['appearance', 'string'],
  2: ['renderedPngPath', 'string'],
  3: ['elementBoxesPbPath', 'string'],
  4: ['thumbnailPngPath', 'string'],
  5: ['screenSiteId', 'string'],
}

const CompiledJourneyStepRecord = {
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
}

const CompiledJourneyRecord = {
  1: ['journeyId', 'string'],
  2: ['displayTitle', 'string'],
  3: ['worldName', 'string'],
  4: ['startScreenSiteId', 'string'],
  5: ['steps', CompiledJourneyStepRecord, true],
  6: ['startRenderedPngPath', 'string'],
  7: ['startCaptures', JourneyStepCaptureRef, true],
  8: ['isTest', 'bool'],
}

const AlignmentRail = {
  1: ['xPt', 'double'],
  2: ['memberCount', 'uint32'],
  3: ['minYPt', 'double'],
  4: ['maxYPt', 'double'],
  5: ['memberNodeIds', 'string', true],
}

const OpticalAuditFinding = {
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
}

const ScreenLayoutAudit = {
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

const LayoutAuditReport = {
  1: ['schemaVersion', 'uint32'],
  2: ['buildId', 'string'],
  3: ['totalScreens', 'uint32'],
  4: ['errorCount', 'uint32'],
  5: ['warningCount', 'uint32'],
  6: ['incompleteCount', 'uint32'],
  7: ['screens', ScreenLayoutAudit, true],
}

const PresentationWarning = {
  1: ['code', 'string'],
  2: ['title', 'string'],
  3: ['detail', 'string'],
  4: ['suggestedFix', 'string'],
  5: ['sourceLocation', SourceCodeLocation],
}

const ApplicationScreenGraph = {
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
}

const utf8 = new TextDecoder('utf-8', { fatal: true })

// Length-delimited messages have their own bounded view. Truncated geometry
// must never silently become a valid audit containing zero findings.
function decode(schema, bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length)
  let pos = 0
  function take(n) {
    const start = pos
    pos += n
    if (pos > bytes.length) throw Error('Truncated Protobuf field')
    return start
  }
  function varint() {
    let n = 0
    for (let shift = 0; shift < 70; shift += 7) {
      const b = view.getUint8(take(1))
      n += (b & 127) * 2 ** shift
      if (b < 128) return n
    }
    throw Error('Invalid Protobuf varint')
  }
  const result = {}
  for (const [key, type, repeated] of Object.values(schema)) {
    if (repeated) result[key] = []
    else if (Array.isArray(type)) result[key] = type[0]
    else if (typeof type === 'object') result[key] = null
    else result[key] = type === 'string' ? '' : type === 'bool' ? false : 0
  }
  while (pos < bytes.length) {
    const tag = varint(), wire = tag & 7
    const field = schema[tag >>> 3]
    if (!field) {
      if (wire === 0) varint()
      else if (wire === 1) take(8)
      else if (wire === 2) take(varint())
      else if (wire === 5) take(4)
      else throw Error('Unsupported Protobuf wire type')
      continue
    }
    const [key, type, repeated] = field
    const nested = typeof type === 'object' && !Array.isArray(type)
    const expected = nested || type === 'string' ? 2 : type === 'double' ? 1 : 0
    if (wire !== expected) throw Error('Invalid Protobuf field ' + key)
    let value
    if (wire === 2) {
      const start = take(varint())
      const data = bytes.subarray(start, pos)
      value = nested ? decode(type, data) : utf8.decode(data)
    } else if (wire === 1) {
      value = view.getFloat64(take(8), true)
    } else {
      value = varint()
      if (type === 'bool') value = value !== 0
      if (Array.isArray(type)) value = type[value] ?? value
    }
    if (repeated) result[key].push(value)
    else result[key] = value
  }
  return result
}

export const decodeApplicationScreenGraph = data => decode(ApplicationScreenGraph, new Uint8Array(data))
export const decodeLayoutAuditReport = data => decode(LayoutAuditReport, new Uint8Array(data))
export const decodeSampleDataScenarioManifest = data => decode(SampleDataScenarioManifest, new Uint8Array(data))
export const decodeRenderedScreenElementBoxes = data => decode(RenderedScreenElementBoxes, new Uint8Array(data))
export const decodeScreenGeometryIndex = data => decode({1:['screens', RenderedScreenElementBoxes, true]}, new Uint8Array(data))
