package stebelang

import (
	"fmt"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"unicode"

	"github.com/joshp123/stebe/gen/go/stebev1"
)

// BuildScreenGraphFromCompiled translates the Blood compiler's `app_graph.pb` (`CompiledApplicationGraph`)
// directly into `stebev1.ApplicationScreenGraph` and `stebev1.SampleDataScenarioManifest` using the
// canonical `(screenSiteId, stateId)` contract shared with `StebeStoryboardHost.swift`:
//   - Root state:   `<FlowName>.<stateName>`, stateId `<worldName>`
//   - Route:        `<FlowName>.<routeName>`, stateId `<worldName>`
//   - Sheet action: `<FlowName>.sheet.<actionName>`, stateId `<worldName>`
//   - Alert/dialog: `<FlowName>.alert.<alertName>`, stateId `<worldName>`
func BuildScreenGraphFromCompiled(
	cg *CompiledApplicationGraph,
	absAppDir string,
	sourceTreeHash string,
	buildID string,
	builtAtUnixMs int64,
	renderSkipped bool,
) (*stebev1.ApplicationScreenGraph, *stebev1.SampleDataScenarioManifest) {
	appName := cg.AppName
	if appName == "" {
		appName = filepath.Base(absAppDir)
	}
	appID := "dev.stebe." + slugifyGraphID(appName)

	worlds := cg.Worlds
	if len(worlds) == 0 {
		worlds = []CompiledWorld{{Name: "default", FixtureExpr: "default"}}
	}
	defaultScenarioID := worlds[0].Name

	renderBackend := "stebe_lang_native_catalyst"
	if renderSkipped {
		renderBackend = "stebe_lang_compiled_graph"
	}

	lockedAppearance := ""
	if cg.Appearance == "light" || cg.Appearance == "dark" {
		lockedAppearance = cg.Appearance
	}

	layoutAuditPbPath := ""
	if !renderSkipped {
		layoutAuditPbPath = "layout_audit.pb"
	}

	initialOverallCoverage := stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
	if renderSkipped {
		initialOverallCoverage = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
	}

	graph := &stebev1.ApplicationScreenGraph{
		SchemaVersion:         3,
		AppIdentifier:         appID,
		AppDisplayName:        appName,
		BuildId:               buildID,
		SourceTreeHash:        sourceTreeHash,
		BuiltAtUnixMs:         builtAtUnixMs,
		RenderBackend:         renderBackend,
		LockedAppearance:      lockedAppearance,
		LayoutAuditPbPath:     layoutAuditPbPath,
		OverallCoverageStatus: initialOverallCoverage,
		DeviceProfiles: []*stebev1.DeviceHardwareProfile{
			{
				ProfileId:       "iphone-17-pro",
				DisplayName:     "iPhone 17 Pro",
				LogicalWidthPt:  402,
				LogicalHeightPt: 874,
				PixelScale:      3.0,
				CornerRadiusPt:  55,
				SafeAreaInsetsPt: &stebev1.EdgeInsetsPoints{
					Top: 62, Leading: 0, Bottom: 34, Trailing: 0,
				},
				TopCutoutKind: "dynamic_island",
			},
			{
				ProfileId:       "iphone-12-mini",
				DisplayName:     "iPhone 12 mini",
				LogicalWidthPt:  375,
				LogicalHeightPt: 812,
				PixelScale:      3.0,
				CornerRadiusPt:  44,
				SafeAreaInsetsPt: &stebev1.EdgeInsetsPoints{
					Top: 50, Leading: 0, Bottom: 34, Trailing: 0,
				},
				TopCutoutKind: "notch",
			},
		},
		DynamicTypePresets: []*stebev1.DynamicTypePreset{
			{PresetId: "default", DisplayName: "Default (100%)"},
			{PresetId: "accessibility_large", DisplayName: "Large Text (AX1)"},
		},
	}

	scenarioManifest := &stebev1.SampleDataScenarioManifest{
		SchemaVersion:     2,
		DefaultScenarioId: defaultScenarioID,
	}
	for _, w := range worlds {
		graph.AvailableScenarioIds = append(graph.AvailableScenarioIds, w.Name)
		scenarioManifest.Scenarios = append(scenarioManifest.Scenarios, &stebev1.SampleDataScenarioSummary{
			ScenarioId:   w.Name,
			DisplayTitle: humanizeGraphSymbol(w.Name),
			Description:  w.FixtureExpr,
		})
	}

	moduleFileByName := make(map[string]string, len(cg.Modules))
	for _, m := range cg.Modules {
		rel := m.FilePath
		if rel != "" && filepath.IsAbs(rel) {
			if r, err := filepath.Rel(absAppDir, rel); err == nil && !strings.HasPrefix(r, "..") {
				rel = filepath.ToSlash(r)
			} else {
				rel = filepath.Base(rel)
			}
		}
		moduleFileByName[m.Name] = rel
	}

	compByQName := make(map[string]CompiledComponent, len(cg.Components))
	compQNameByShort := make(map[string]string, len(cg.Components))
	childControlLabel := make(map[string]string)   // "ComponentShort.actionName" -> direct UI control label
	childControlDirect := make(map[string]bool)    // true when label came from a visible Button/ToolbarButton/NavigationLink
	for _, c := range cg.Components {
		compByQName[c.QualifiedName] = c
		shortComp := shortGraphSymbol(c.QualifiedName)
		compQNameByShort[shortComp] = c.QualifiedName
		for _, wc := range c.WiredControls {
			if wc.ControlKind == "ChildCallback" || wc.LabelExpr == "" {
				continue
			}
			k := shortComp + "." + wc.ActionName
			isDirectBtn := wc.ControlKind == "Button" || wc.ControlKind == "ToolbarButton" || wc.ControlKind == "NavigationLink"
			if isDirectBtn && !childControlDirect[k] {
				childControlLabel[k] = cleanControlLabelExpr(wc.LabelExpr)
				childControlDirect[k] = true
			} else if childControlLabel[k] == "" {
				childControlLabel[k] = cleanControlLabelExpr(wc.LabelExpr)
			}
		}
	}
	// Resolve multi-level callback forwarding transitively through both explicit ChildCallbacks
	// and component call trees (e.g. TodayRemindersScreen -> ReminderFlatList -> ReminderTaskRow).
	for pass := 0; pass < 6; pass++ {
		changed := false
		for _, c := range cg.Components {
			shortComp := shortGraphSymbol(c.QualifiedName)
			for _, wc := range c.WiredControls {
				if wc.ControlKind != "ChildCallback" || wc.LabelExpr == "" {
					continue
				}
				k := shortComp + "." + wc.ActionName
				if resolved := childControlLabel[wc.LabelExpr]; resolved != "" {
					if childControlLabel[k] == "" || (childControlDirect[wc.LabelExpr] && !childControlDirect[k]) {
						childControlLabel[k] = resolved
						childControlDirect[k] = childControlDirect[wc.LabelExpr]
						changed = true
					}
				}
			}
			for _, childQName := range c.CalledComponents {
				childShort := shortGraphSymbol(childQName)
				prefix := childShort + "."
				for ck, lbl := range childControlLabel {
					if !strings.HasPrefix(ck, prefix) {
						continue
					}
					paramName := strings.TrimPrefix(ck, prefix)
					parentKey := shortComp + "." + paramName
					if childControlLabel[parentKey] == "" || (childControlDirect[ck] && !childControlDirect[parentKey]) {
						childControlLabel[parentKey] = lbl
						childControlDirect[parentKey] = childControlDirect[ck]
						changed = true
					}
				}
			}
		}
		if !changed {
			break
		}
	}

	storyboardBySite := make(map[string]CompiledStoryboardScreen, len(cg.StoryboardScreens))
	for _, sc := range cg.StoryboardScreens {
		storyboardBySite[sc.ScreenSiteID] = sc
	}

	mountedFlowSet := make(map[string]bool)
	if cg.RootFlow != "" {
		mountedFlowSet[cg.RootFlow] = true
		mountedFlowSet[shortGraphSymbol(cg.RootFlow)] = true
	}
	for _, tab := range cg.Tabs {
		if tab.FlowQualifiedName != "" {
			mountedFlowSet[tab.FlowQualifiedName] = true
			mountedFlowSet[shortGraphSymbol(tab.FlowQualifiedName)] = true
		}
	}

	activeFlows := make([]CompiledFlow, 0, len(cg.Flows))
	if len(cg.Tabs) > 0 {
		// Preserve declared `tab` order from the `app` block (e.g. Flights -> Passport -> Alerts).
		flowByKey := make(map[string]CompiledFlow, len(cg.Flows)*2)
		for _, f := range cg.Flows {
			flowByKey[f.QualifiedName] = f
			flowByKey[shortGraphSymbol(f.QualifiedName)] = f
		}
		seenFlow := make(map[string]bool, len(cg.Tabs))
		for _, tab := range cg.Tabs {
			if f, ok := flowByKey[tab.FlowQualifiedName]; ok && !seenFlow[f.QualifiedName] {
				activeFlows = append(activeFlows, f)
				seenFlow[f.QualifiedName] = true
			} else if f, ok := flowByKey[shortGraphSymbol(tab.FlowQualifiedName)]; ok && !seenFlow[f.QualifiedName] {
				activeFlows = append(activeFlows, f)
				seenFlow[f.QualifiedName] = true
			}
		}
	} else {
		for _, f := range cg.Flows {
			if len(mountedFlowSet) > 0 && !mountedFlowSet[f.QualifiedName] && !mountedFlowSet[shortGraphSymbol(f.QualifiedName)] {
				continue
			}
			activeFlows = append(activeFlows, f)
		}
	}
	if len(activeFlows) == 0 {
		activeFlows = cg.Flows
	}

	isMultiFlow := len(cg.Tabs) > 0 || (cg.RootFlow == "" && len(activeFlows) >= 2)
	expandTransitiveComponents := func(roots []string) []string {
		visited := map[string]bool{}
		queue := append([]string{}, roots...)
		var ordered []string
		for len(queue) > 0 {
			cur := queue[0]
			queue = queue[1:]
			if visited[cur] {
				continue
			}
			visited[cur] = true
			ordered = append(ordered, cur)
			if comp, ok := compByQName[cur]; ok {
				for _, child := range comp.CalledComponents {
					if !visited[child] {
						queue = append(queue, child)
					}
				}
			}
		}
		return ordered
	}

	siteByID := make(map[string]*stebev1.ScreenSiteDefinition)
	compScreens := make(map[string]map[string]bool)
	compFlows := make(map[string]map[string]bool)

	recordCompUsage := func(compQName, siteID, flowID string) {
		if compQName == "" {
			return
		}
		if compScreens[compQName] == nil {
			compScreens[compQName] = map[string]bool{}
		}
		compScreens[compQName][siteID] = true
		if compFlows[compQName] == nil {
			compFlows[compQName] = map[string]bool{}
		}
		compFlows[compQName][flowID] = true
	}

	makeStackedStates := func(callerSiteID string) []*stebev1.StackedScreenState {
		states := make([]*stebev1.StackedScreenState, 0, len(worlds))
		for i, w := range worlds {
			states = append(states, &stebev1.StackedScreenState{
				StateId:            w.Name,
				DisplayTitle:       humanizeGraphSymbol(w.Name),
				StateGroup:         "world",
				IsDefaultState:     i == 0,
				CallerScreenSiteId: callerSiteID,
				ScenarioId:         w.Name,
				ModelStateSummary:  w.FixtureExpr,
			})
		}
		return states
	}

	edgeCounter := 0
	for _, flow := range activeFlows {
		flowName := shortGraphSymbol(flow.QualifiedName)
		flowFile := moduleFileByName[flow.ModuleName]
		flowLoc := &stebev1.SourceCodeLocation{
			RelativeFilePath: flowFile,
			StartLine:        uint32(flow.Line),
		}

		pushedRoutes := map[string]bool{}
		stateDeclByName := map[string]CompiledStateDecl{}
		for _, sd := range flow.StateDecls {
			stateDeclByName[sd.Name] = sd
			if sd.IsRoute {
				pushedRoutes[sd.Name] = true
			}
		}
		callersByState := map[string][]string{}
		addCaller := func(targetKey, callerSiteID string) {
			if !containsString(callersByState[targetKey], callerSiteID) {
				callersByState[targetKey] = append(callersByState[targetKey], callerSiteID)
			}
		}

		// Prioritize direct UI controls (ToolbarButton/Button/NavigationLink) over ChildCallback;
		// for ChildCallback, resolve the child component's actual UI control label when available.
		wiredLabelByKey := map[string]string{}
		wiredControlIDByKey := map[string]string{}
		wiredIsDirect := map[string]bool{}
		for _, wc := range flow.WiredControls {
			key := wc.FromState + "|" + wc.ActionName
			direct := wc.ControlKind != "ChildCallback"
			lbl := ""
			if direct {
				lbl = cleanControlLabelExpr(wc.LabelExpr)
			} else if resolved := childControlLabel[wc.LabelExpr]; resolved != "" {
				lbl = resolved
			} else if wc.LabelExpr != "" {
				lbl = cleanControlLabelExpr(wc.LabelExpr)
			}
			if direct && !wiredIsDirect[key] {
				wiredIsDirect[key] = true
				if lbl != "" {
					wiredLabelByKey[key] = lbl
				}
				if wc.ControlID != "" {
					wiredControlIDByKey[key] = wc.ControlID
				}
			} else {
				if wiredLabelByKey[key] == "" && lbl != "" {
					wiredLabelByKey[key] = lbl
				}
				if wiredControlIDByKey[key] == "" && wc.ControlID != "" {
					wiredControlIDByKey[key] = wc.ControlID
				}
			}
		}

		for _, tr := range flow.Transitions {
			if tr.Kind == "push" || tr.Kind == "event_push" {
				pushedRoutes[tr.TargetState] = true
				for _, fs := range tr.FromStates {
					addCaller(tr.TargetState, flowName+"."+fs)
				}
			}
		}

		initialState := flow.InitialState
		if initialState == "" && len(flow.States) > 0 {
			initialState = flow.States[0]
		}
		initialSiteID := flowName + "." + initialState
		if graph.EntryScreenSiteId == "" {
			graph.EntryScreenSiteId = initialSiteID
		}

		regionKind := "root_flow"
		if isMultiFlow {
			regionKind = "main_tab"
		}
		graph.Regions = append(graph.Regions, &stebev1.ApplicationRegion{
			RegionId:          flowName,
			DisplayTitle:      humanizeGraphSymbol(flowName),
			RegionKind:        regionKind,
			RootScreenSiteIds: []string{initialSiteID},
		})

		var orderedFlowSiteIDs []string
		var flowEdgeIDs []string

		for _, st := range flow.States {
			siteID := flowName + "." + st
			presKind := "root_screen"
			cov := stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
			if pushedRoutes[st] {
				presKind = "pushed_detail"
			} else if st == initialState && isMultiFlow {
				presKind = "root_tab"
			}
			if sc, ok := storyboardBySite[siteID]; ok && !sc.HasStoryboardJob {
				presKind = "static_unreached"
				cov = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNSPECIFIED
			}
			callers := callersByState[st]
			primaryCaller := ""
			if len(callers) > 0 {
				primaryCaller = callers[0]
			}
			rawStateComps := flow.UsedComponents
			rawStateRoles := flow.UsedRoles
			if sd, ok := stateDeclByName[st]; ok && len(flow.StateDecls) > 0 {
				rawStateComps = sd.UsedComponents
				rawStateRoles = sd.UsedRoles
			}
			stateComps := expandTransitiveComponents(rawStateComps)
			stateCompShortNames := make([]string, 0, len(stateComps))
			for _, cq := range stateComps {
				stateCompShortNames = append(stateCompShortNames, shortGraphSymbol(cq))
			}
			site := &stebev1.ScreenSiteDefinition{
				ScreenSiteId:         siteID,
				DisplayTitle:         humanizeGraphSymbol(st),
				RegionId:             flowName,
				SwiftTypeName:        siteID,
				PresentationKind:     presKind,
				SourceLocation:       flowLoc,
				CallerScreenSiteIds:  callers,
				ParticipatingFlowIds: []string{flowName},
				StackedStates:        makeStackedStates(primaryCaller),
				UsedComponentNames:   stateCompShortNames,
				UsedDesignTokenNames: append([]string(nil), rawStateRoles...),
				CoverageStatus:       cov,
			}
			siteByID[siteID] = site
			graph.ScreenSites = append(graph.ScreenSites, site)
			orderedFlowSiteIDs = append(orderedFlowSiteIDs, siteID)
			for _, cq := range stateComps {
				recordCompUsage(cq, siteID, flowName)
			}
		}

		for _, tr := range flow.Transitions {
			switch tr.Kind {
			case "sheet", "event_sheet":
				siteID := flowName + ".sheet." + tr.ActionName
				site, exists := siteByID[siteID]
				if !exists {
					sheetType := tr.TargetState
					if sheetType == "" {
						sheetType = tr.ActionName
					}
					var usedComps []string
					if qn, ok := compQNameByShort[sheetType]; ok {
						for _, cq := range expandTransitiveComponents([]string{qn}) {
							usedComps = append(usedComps, shortGraphSymbol(cq))
							recordCompUsage(cq, siteID, flowName)
						}
					}
					primaryCaller := ""
					if len(tr.FromStates) > 0 {
						primaryCaller = flowName + "." + tr.FromStates[0]
					}
					presKind := "modal_sheet"
					cov := stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
					if sc, ok := storyboardBySite[siteID]; ok && !sc.HasStoryboardJob {
						presKind = "static_unreached"
						cov = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNSPECIFIED
					}
					site = &stebev1.ScreenSiteDefinition{
						ScreenSiteId:         siteID,
						DisplayTitle:         humanizeGraphSymbol(tr.ActionName),
						RegionId:             flowName,
						SwiftTypeName:        sheetType,
						PresentationKind:     presKind,
						SourceLocation:       &stebev1.SourceCodeLocation{RelativeFilePath: flowFile, StartLine: uint32(tr.Line)},
						ParticipatingFlowIds: []string{flowName},
						StackedStates:        makeStackedStates(primaryCaller),
						UsedComponentNames:   usedComps,
						CoverageStatus:       cov,
					}
					siteByID[siteID] = site
					graph.ScreenSites = append(graph.ScreenSites, site)
					orderedFlowSiteIDs = append(orderedFlowSiteIDs, siteID)
				}
				for _, fs := range tr.FromStates {
					callerID := flowName + "." + fs
					if !containsString(site.CallerScreenSiteIds, callerID) {
						site.CallerScreenSiteIds = append(site.CallerScreenSiteIds, callerID)
					}
				}

			case "alert", "event_alert":
				alertName := tr.TargetState
				if alertName == "" {
					alertName = tr.ActionName
				}
				siteID := flowName + ".alert." + alertName
				site, exists := siteByID[siteID]
				if !exists {
					primaryCaller := ""
					if len(tr.FromStates) > 0 {
						primaryCaller = flowName + "." + tr.FromStates[0]
					}
					presKind := "modal_sheet"
					cov := stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
					if sc, ok := storyboardBySite[siteID]; ok && !sc.HasStoryboardJob {
						presKind = "static_unreached"
						cov = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNSPECIFIED
					}
					site = &stebev1.ScreenSiteDefinition{
						ScreenSiteId:         siteID,
						DisplayTitle:         humanizeGraphSymbol(alertName) + " Alert",
						RegionId:             flowName,
						SwiftTypeName:        flowName + "." + alertName,
						PresentationKind:     presKind,
						SourceLocation:       &stebev1.SourceCodeLocation{RelativeFilePath: flowFile, StartLine: uint32(tr.Line)},
						ParticipatingFlowIds: []string{flowName},
						StackedStates:        makeStackedStates(primaryCaller),
						CoverageStatus:       cov,
					}
					siteByID[siteID] = site
					graph.ScreenSites = append(graph.ScreenSites, site)
					orderedFlowSiteIDs = append(orderedFlowSiteIDs, siteID)
				}
				for _, fs := range tr.FromStates {
					callerID := flowName + "." + fs
					if !containsString(site.CallerScreenSiteIds, callerID) {
						site.CallerScreenSiteIds = append(site.CallerScreenSiteIds, callerID)
					}
				}
			}
		}

		seenEdges := map[string]bool{}
		seenUnverified := map[string]bool{}
		for _, tr := range flow.Transitions {
			isExternalEvent := strings.HasPrefix(tr.Kind, "event_")
			var fixedTargetSiteID string
			var navKind stebev1.NavigationTransitionKind
			isPop := false
			isAlertPop := false
			isAlertPopToRoot := false
			isAlertDismiss := false
			switch tr.Kind {
			case "sheet", "event_sheet":
				fixedTargetSiteID = flowName + ".sheet." + tr.ActionName
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_SHEET
			case "alert", "event_alert":
				alertName := tr.TargetState
				if alertName == "" {
					alertName = tr.ActionName
				}
				fixedTargetSiteID = flowName + ".alert." + alertName
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_POPOVER
			case "push", "event_push", "alert_push":
				if tr.TargetState == "" {
					continue
				}
				fixedTargetSiteID = flowName + "." + tr.TargetState
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_PUSH
			case "pop", "event_pop":
				isPop = true
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_DISMISS
			case "alert_pop":
				isAlertPop = true
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_DISMISS
			case "alert_popToRoot":
				isAlertPopToRoot = true
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_DISMISS
			case "alert_dismiss":
				isAlertDismiss = true
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_DISMISS
			case "alert_become":
				if tr.TargetState == "" {
					continue
				}
				fixedTargetSiteID = flowName + "." + tr.TargetState
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_REPLACE
			case "tab":
				if tr.TargetState == "" {
					continue
				}
				fixedTargetSiteID = flowName + "." + tr.TargetState
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_TAB_SWITCH
			default:
				if tr.TargetState == "" {
					continue
				}
				fixedTargetSiteID = flowName + "." + tr.TargetState
				navKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_REPLACE
			}

			for _, fs := range tr.FromStates {
				sourceSiteID := flowName + "." + fs
				sourceSite, ok := siteByID[sourceSiteID]
				if !ok {
					continue
				}
				var targets []string
				if isPop {
					if tr.TargetState != "" {
						targets = []string{flowName + "." + tr.TargetState}
					} else if len(callersByState[fs]) > 0 {
						targets = callersByState[fs]
					} else {
						targets = []string{initialSiteID}
					}
				} else if isAlertPopToRoot {
					targets = []string{initialSiteID}
				} else if isAlertDismiss {
					if len(sourceSite.CallerScreenSiteIds) > 0 {
						targets = sourceSite.CallerScreenSiteIds
					} else {
						targets = []string{initialSiteID}
					}
				} else if isAlertPop {
					for _, callerID := range sourceSite.CallerScreenSiteIds {
						callerState := strings.TrimPrefix(callerID, flowName+".")
						if len(callersByState[callerState]) > 0 {
							for _, parentID := range callersByState[callerState] {
								if !containsString(targets, parentID) {
									targets = append(targets, parentID)
								}
							}
						} else if !containsString(targets, initialSiteID) {
							targets = append(targets, initialSiteID)
						}
					}
					if len(targets) == 0 {
						targets = []string{initialSiteID}
					}
				} else {
					targets = []string{fixedTargetSiteID}
				}

				for _, targetSiteID := range targets {
					if _, ok := siteByID[targetSiteID]; !ok {
						continue
					}
					edgeKind := navKind
					if sourceSiteID == targetSiteID && edgeKind == stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_REPLACE {
						edgeKind = stebev1.NavigationTransitionKind_NAVIGATION_TRANSITION_KIND_WITHIN_SCREEN_STATE_CHANGE
					}

					label := wiredLabelByKey[fs+"|"+tr.ActionName]
					if label == "" {
						if strings.HasPrefix(tr.Kind, "alert_") {
							label = tr.ActionName
						} else {
							label = humanizeGraphSymbol(tr.ActionName)
						}
					}
					if tr.OutcomeCase != "" {
						label = fmt.Sprintf("%s (%s)", label, tr.OutcomeCase)
					}

					cov := stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
					vsrc := "verified_compiled_graph"
					if isExternalEvent {
						cov = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNVERIFIED
						vsrc = "unverified_external_event"
						uvKey := sourceSiteID + "|" + tr.ActionName
						if !seenUnverified[uvKey] {
							seenUnverified[uvKey] = true
							uv := &stebev1.UnverifiedInteractionSite{
								UnverifiedId:   fmt.Sprintf("uv-%s-%s", slugifyGraphID(sourceSiteID), slugifyGraphID(tr.ActionName)),
								ScreenSiteId:   sourceSiteID,
								StateId:        defaultScenarioID,
								ControlLabel:   tr.ActionName,
								UnverifiedKind: "external_event",
								Reason:         "external event; not triggered by a UI control",
								SourceLocation: &stebev1.SourceCodeLocation{RelativeFilePath: flowFile, StartLine: uint32(tr.Line)},
							}
							graph.UnverifiedSites = append(graph.UnverifiedSites, uv)
							sourceSite.UnverifiedSites = append(sourceSite.UnverifiedSites, uv)
						}
					}

					for _, w := range worlds {
						dedupKey := sourceSiteID + "|" + w.Name + "|" + tr.ActionName + "|" + tr.OutcomeCase + "|" + targetSiteID
						if seenEdges[dedupKey] {
							continue
						}
						seenEdges[dedupKey] = true
						edgeCounter++
						edgeID := fmt.Sprintf("e-%03d-%s", edgeCounter, slugifyGraphID(tr.ActionName))
						graph.TransitionEdges = append(graph.TransitionEdges, &stebev1.NavigationTransitionEdge{
							EdgeId:             edgeID,
							SourceScreenSiteId: sourceSiteID,
							SourceStateId:      w.Name,
							TriggerNodeId:      wiredControlIDByKey[fs+"|"+tr.ActionName],
							TargetScreenSiteId: targetSiteID,
							TargetStateId:      w.Name,
							ActionName:         tr.ActionName,
							HumanLabel:         label,
							TransitionKind:     edgeKind,
							FlowIds:            []string{flowName},
							CoverageStatus:     cov,
							VerificationSource: vsrc,
							ScenarioId:         w.Name,
						})
						flowEdgeIDs = append(flowEdgeIDs, edgeID)
					}
				}
			}
		}

		graph.NamedFlows = append(graph.NamedFlows, &stebev1.NamedUserFlow{
			FlowId:               flowName,
			DisplayTitle:         humanizeGraphSymbol(flowName),
			EntryScreenSiteId:    initialSiteID,
			OrderedScreenSiteIds: orderedFlowSiteIDs,
			EdgeIds:              flowEdgeIDs,
			CoverageStatus:       stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED,
		})
	}

	for _, c := range cg.Components {
		compName := shortGraphSymbol(c.QualifiedName)
		childNames := make([]string, 0, len(c.CalledComponents))
		for _, ch := range c.CalledComponents {
			childNames = append(childNames, shortGraphSymbol(ch))
		}
		var screenIDs []string
		for sid := range compScreens[c.QualifiedName] {
			screenIDs = append(screenIDs, sid)
		}
		sort.Strings(screenIDs)

		var flowIDs []string
		for fid := range compFlows[c.QualifiedName] {
			flowIDs = append(flowIDs, fid)
		}
		sort.Strings(flowIDs)

		graph.ReusableComponents = append(graph.ReusableComponents, &stebev1.ReusableComponentUsageRecord{
			ComponentName: compName,
			DefinitionLocation: &stebev1.SourceCodeLocation{
				RelativeFilePath: moduleFileByName[c.ModuleName],
				StartLine:        uint32(c.Line),
			},
			IsSharedAcrossScreens: len(screenIDs) >= 2,
			UsedInScreenSiteIds:   screenIDs,
			UsedInFlowIds:         flowIDs,
			ChildComponentNames:   childNames,
			UsedDesignTokenNames:  append([]string(nil), c.UsedRoles...),
		})
	}

	for _, r := range cg.Roles {
		graph.DesignTokens = append(graph.DesignTokens, &stebev1.DesignTokenDeclaration{
			TokenAxis: "role",
			TokenName: r.QualifiedName,
		})
	}

	// Copy compiler-resolved journeys verbatim (never invent or reconstruct journeys in Go).
	for _, j := range cg.Journeys {
		displayTitle := strings.TrimSpace(j.DisplayTitle)
		if displayTitle == "" {
			displayTitle = humanizeGraphSymbol(j.Name)
		}
		worldName := strings.TrimSpace(j.WorldName)
		if worldName == "" {
			worldName = defaultScenarioID
		}
		startSite := strings.TrimSpace(j.StartScreenSiteID)
		if startSite == "" && len(j.ResolvedSteps) > 0 {
			startSite = j.ResolvedSteps[0].ScreenSiteID
		}
		steps := make([]*stebev1.CompiledJourneyStepRecord, 0, len(j.ResolvedSteps))
		for _, rs := range j.ResolvedSteps {
			steps = append(steps, &stebev1.CompiledJourneyStepRecord{
				ScreenSiteId:       rs.ScreenSiteID,
				StateId:            rs.StateID,
				ActionName:         rs.ActionName,
				HumanLabel:         rs.HumanLabel,
				ControlId:          rs.ControlID,
				TargetScreenSiteId: rs.TargetScreenSiteID,
				TargetStateId:      rs.TargetStateID,
				RenderedPngPath:    rs.RenderedPngPath,
				StateSummary:       rs.StateSummary,
			})
		}
		graph.Journeys = append(graph.Journeys, &stebev1.CompiledJourneyRecord{
			JourneyId:            j.Name,
			DisplayTitle:         displayTitle,
			WorldName:            worldName,
			StartScreenSiteId:    startSite,
			Steps:                steps,
			StartRenderedPngPath: j.StartRenderedPngPath,
		})
	}

	// Derive initial honest coverage status from compiled graph state (updated again once
	// native layout audit completes via ApplyLayoutAuditCoverage).
	if renderSkipped {
		graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
		for _, s := range graph.ScreenSites {
			if s.CoverageStatus == stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
				s.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
			}
		}
		for _, f := range graph.NamedFlows {
			f.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
		}
	} else {
		hasUnverifiedOrUnreached := len(graph.UnverifiedSites) > 0
		for _, s := range graph.ScreenSites {
			if s.PresentationKind == "static_unreached" || len(s.UnverifiedSites) > 0 ||
				s.CoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
				hasUnverifiedOrUnreached = true
				break
			}
		}
		if hasUnverifiedOrUnreached {
			graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
		} else {
			graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
		}
	}

	return graph, scenarioManifest
}

// ApplyResolvedJourneyControls updates compiled journey step `control_id`, `human_label`,
// and runtime-derived `state_summary` captions from `StebeJourneyRunner.swift` outputs.
func ApplyResolvedJourneyControls(
	graph *stebev1.ApplicationScreenGraph,
	controls map[string]map[int]ResolvedJourneyControl,
	expectedScreens []ExpectedScreenAudit,
) {
	if graph == nil {
		return
	}
	navByKey := make(map[string]string, len(expectedScreens))
	for _, es := range expectedScreens {
		if nt := strings.TrimSpace(es.NavTitle); nt != "" {
			navByKey[es.ScreenSiteID+"|"+es.StateID] = nt
		}
	}
	for _, j := range graph.Journeys {
		byStep := controls[j.JourneyId]
		for idx, st := range j.Steps {
			if rc, hit := byStep[idx]; hit {
				if strings.TrimSpace(rc.ControlID) != "" {
					st.ControlId = rc.ControlID
				}
				if strings.TrimSpace(rc.HumanLabel) != "" {
					st.HumanLabel = rc.HumanLabel
				}
			}
			if !strings.HasPrefix(st.StateSummary, "Edit ") {
				siteKey := fmt.Sprintf("journey.%s.step_%d|%s", j.JourneyId, idx, j.WorldName)
				if nt := navByKey[siteKey]; nt != "" {
					st.StateSummary = nt
				}
			}
		}
	}
}

// parseJourneyStepSiteID recognizes per-step journey capture screen_site_ids emitted by
// `StebeStoryboardHost.swift` in the form `journey.<journeyName>.start` (before step 0) or
// `journey.<journeyName>.step_<idx>` (after step `idx`, 0-based).
func parseJourneyStepSiteID(siteID string) (journeyName string, stepIdx int, isStart bool, ok bool) {
	if !strings.HasPrefix(siteID, "journey.") {
		return "", 0, false, false
	}
	rest := strings.TrimPrefix(siteID, "journey.")
	if strings.HasSuffix(rest, ".start") {
		name := strings.TrimSuffix(rest, ".start")
		if name == "" {
			return "", 0, false, false
		}
		return name, -1, true, true
	}
	marker := strings.LastIndex(rest, ".step_")
	if marker <= 0 {
		return "", 0, false, false
	}
	name := rest[:marker]
	idxStr := rest[marker+len(".step_"):]
	idx, err := strconv.Atoi(idxStr)
	if err != nil || idx < 0 {
		return "", 0, false, false
	}
	return name, idx, false, true
}

// ApplyLayoutAuditCoverage propagates honest measurement coverage from `LayoutAuditReport`
// into `ApplicationScreenGraph.overall_coverage_status`, per-screen `coverage_status`, and
// `named_flows`. Never claims EXHAUSTIVELY_CHECKED when rendering was skipped, any screen is
// BLIND/INCOMPLETE/missing, or unverified interaction sites remain.
func ApplyLayoutAuditCoverage(
	graph *stebev1.ApplicationScreenGraph,
	audit *stebev1.LayoutAuditReport,
	renderSkipped bool,
) {
	if graph == nil {
		return
	}
	if renderSkipped {
		graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
		for _, s := range graph.ScreenSites {
			if s.CoverageStatus == stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
				s.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
			}
		}
		for _, f := range graph.NamedFlows {
			f.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE
		}
		return
	}

	hasIncompleteOrBlind := audit == nil
	hasUnverifiedOrUnreached := len(graph.UnverifiedSites) > 0
	auditBySite := map[string][]*stebev1.ScreenLayoutAudit{}

	if audit != nil {
		if audit.ErrorCount > 0 || audit.IncompleteCount > 0 {
			hasIncompleteOrBlind = true
		}
		for _, sc := range audit.Screens {
			auditBySite[sc.ScreenSiteId] = append(auditBySite[sc.ScreenSiteId], sc)
			if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_COMPLETE {
				hasIncompleteOrBlind = true
			}
			for _, f := range sc.Findings {
				if f.Code == "E_MISSING_CAPTURE" || f.Code == "E_CAPTURE_BLIND" {
					hasIncompleteOrBlind = true
				}
			}
		}
	}

	siteByID := make(map[string]*stebev1.ScreenSiteDefinition, len(graph.ScreenSites))
	for _, site := range graph.ScreenSites {
		siteByID[site.ScreenSiteId] = site
		if site.PresentationKind == "static_unreached" || len(site.UnverifiedSites) > 0 {
			hasUnverifiedOrUnreached = true
		}
		if audit == nil {
			if site.CoverageStatus == stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
				site.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
			}
			continue
		}
		siteAudits := auditBySite[site.ScreenSiteId]
		if len(siteAudits) == 0 {
			if site.PresentationKind != "static_unreached" {
				site.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNVERIFIED
				hasIncompleteOrBlind = true
			}
			continue
		}
		anyBlind := false
		anyIncomplete := false
		for _, sa := range siteAudits {
			switch sa.CoverageStatus {
			case stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_BLIND:
				anyBlind = true
			case stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_COMPLETE:
				// complete
			default:
				anyIncomplete = true
			}
		}
		switch {
		case anyBlind:
			site.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_UNVERIFIED
			hasIncompleteOrBlind = true
		case anyIncomplete || len(site.UnverifiedSites) > 0:
			site.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
			if anyIncomplete {
				hasIncompleteOrBlind = true
			}
		default:
			site.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
		}
	}

	if hasIncompleteOrBlind || hasUnverifiedOrUnreached {
		graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
	} else {
		graph.OverallCoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
	}

	for _, flow := range graph.NamedFlows {
		flowComplete := !hasIncompleteOrBlind
		for _, sid := range flow.OrderedScreenSiteIds {
			if s, ok := siteByID[sid]; ok && s.CoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
				flowComplete = false
				break
			}
		}
		if flowComplete {
			flow.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED
		} else {
			flow.CoverageStatus = stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT
		}
	}
}

// ReconcileGraphWithRenderedArtifacts attaches native rendered fragments onto the compiled graph,
// wires per-step journey renders (`journey.<name>.step_<idx>`) directly onto `graph.Journeys`
// without polluting top-level App Tree `screen_sites`, aligns scenario/state IDs with the emitted
// storyboard frames so `stebe serve` shows every tile, and enriches outgoing transition edges with
// real trigger hitboxes from `element_boxes.pb`.
func ReconcileGraphWithRenderedArtifacts(
	graph *stebev1.ApplicationScreenGraph,
	scenarios *stebev1.SampleDataScenarioManifest,
	refs []*stebev1.RenderedScreenFragmentRef,
	boxesBySiteState map[string]*stebev1.RenderedScreenElementBoxes,
) {
	screenRefs := make([]*stebev1.RenderedScreenFragmentRef, 0, len(refs))
	var journeyStepRefs []*stebev1.RenderedScreenFragmentRef
	for _, r := range refs {
		if _, _, _, isJourneyStep := parseJourneyStepSiteID(r.ScreenSiteId); isJourneyStep {
			journeyStepRefs = append(journeyStepRefs, r)
		} else {
			screenRefs = append(screenRefs, r)
		}
	}

	// Wire per-step journey PNG captures directly onto CompiledJourneyRecord without duplicating screen_sites.
	if len(journeyStepRefs) > 0 && len(graph.Journeys) > 0 {
		journeyByID := make(map[string]*stebev1.CompiledJourneyRecord, len(graph.Journeys))
		for _, j := range graph.Journeys {
			journeyByID[j.JourneyId] = j
		}
		isBaselineRef := func(r *stebev1.RenderedScreenFragmentRef) bool {
			return (r.DeviceProfileId == "" || r.DeviceProfileId == "iphone-17-pro") &&
				(r.Appearance == "" || r.Appearance == "light") &&
				(r.DynamicTypeSize == "" || r.DynamicTypeSize == "default")
		}
		assignedBaseline := map[string]bool{}
		seenAppearance := map[string]bool{}
		for _, r := range journeyStepRefs {
			if r.ReferencePngPath == "" {
				continue
			}
			jName, stepIdx, isStart, ok := parseJourneyStepSiteID(r.ScreenSiteId)
			if !ok {
				continue
			}
			jr := journeyByID[jName]
			if jr == nil {
				continue
			}
			appName := strings.ToLower(strings.TrimSpace(r.Appearance))
			if appName == "" {
				appName = "light"
			}
			appKey := fmt.Sprintf("%s|%v|%d|%s", jName, isStart, stepIdx, appName)
			if !seenAppearance[appKey] {
				seenAppearance[appKey] = true
				capRef := &stebev1.JourneyStepCaptureRef{
					Appearance:      appName,
					RenderedPngPath: r.ReferencePngPath,
				}
				if isStart {
					jr.StartCaptures = append(jr.StartCaptures, capRef)
				} else if stepIdx >= 0 && stepIdx < len(jr.Steps) {
					jr.Steps[stepIdx].Captures = append(jr.Steps[stepIdx].Captures, capRef)
				}
			}
			slotKey := fmt.Sprintf("%s|%v|%d", jName, isStart, stepIdx)
			baseline := isBaselineRef(r)
			if assignedBaseline[slotKey] && !baseline {
				continue
			}
			if isStart {
				jr.StartRenderedPngPath = r.ReferencePngPath
				if baseline {
					assignedBaseline[slotKey] = true
				}
			} else if stepIdx >= 0 && stepIdx < len(jr.Steps) {
				jr.Steps[stepIdx].RenderedPngPath = r.ReferencePngPath
				if baseline {
					assignedBaseline[slotKey] = true
				}
			}
		}
	}

	graph.RenderedFragments = screenRefs
	if len(screenRefs) == 0 {
		return
	}

	renderedScenarioSet := map[string]bool{}
	var renderedScenarioOrder []string
	scenarioForSiteState := map[string]string{}
	for _, r := range screenRefs {
		if r.ScenarioId != "" && !renderedScenarioSet[r.ScenarioId] {
			renderedScenarioSet[r.ScenarioId] = true
			renderedScenarioOrder = append(renderedScenarioOrder, r.ScenarioId)
		}
		key := r.ScreenSiteId + "|" + r.StateId
		if scenarioForSiteState[key] == "" && r.ScenarioId != "" {
			scenarioForSiteState[key] = r.ScenarioId
		}
	}

	if len(renderedScenarioOrder) > 0 {
		existingScenarios := map[string]*stebev1.SampleDataScenarioSummary{}
		for _, s := range scenarios.Scenarios {
			existingScenarios[s.ScenarioId] = s
		}
		var syncedScenarios []*stebev1.SampleDataScenarioSummary
		for _, sid := range renderedScenarioOrder {
			if existing, ok := existingScenarios[sid]; ok {
				syncedScenarios = append(syncedScenarios, existing)
			} else {
				syncedScenarios = append(syncedScenarios, &stebev1.SampleDataScenarioSummary{
					ScenarioId:   sid,
					DisplayTitle: humanizeGraphSymbol(sid),
				})
			}
		}
		scenarios.Scenarios = syncedScenarios
		scenarios.DefaultScenarioId = renderedScenarioOrder[0]
		graph.AvailableScenarioIds = renderedScenarioOrder
	}

	siteByID := map[string]*stebev1.ScreenSiteDefinition{}
	for _, site := range graph.ScreenSites {
		siteByID[site.ScreenSiteId] = site
		for _, st := range site.StackedStates {
			if sc, ok := scenarioForSiteState[site.ScreenSiteId+"|"+st.StateId]; ok {
				st.ScenarioId = sc
			}
		}
	}

	for _, r := range screenRefs {
		site, ok := siteByID[r.ScreenSiteId]
		if !ok {
			regionID := ""
			if len(graph.Regions) > 0 {
				regionID = graph.Regions[0].RegionId
			}
			presKind := "root_screen"
			if strings.Contains(r.ScreenSiteId, ".sheet.") || strings.Contains(r.ScreenSiteId, ".alert.") {
				presKind = "modal_sheet"
			}
			site = &stebev1.ScreenSiteDefinition{
				ScreenSiteId:     r.ScreenSiteId,
				DisplayTitle:     humanizeGraphSymbol(shortGraphSymbol(r.ScreenSiteId)),
				RegionId:         regionID,
				SwiftTypeName:    r.ScreenSiteId,
				PresentationKind: presKind,
				CoverageStatus:   stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED,
			}
			siteByID[r.ScreenSiteId] = site
			graph.ScreenSites = append(graph.ScreenSites, site)
		}
		foundState := false
		for _, st := range site.StackedStates {
			if st.StateId == r.StateId && (r.ScenarioId == "" || st.ScenarioId == r.ScenarioId) {
				foundState = true
				break
			}
		}
		if !foundState {
			site.StackedStates = append(site.StackedStates, &stebev1.StackedScreenState{
				StateId:        r.StateId,
				DisplayTitle:   humanizeGraphSymbol(r.StateId),
				StateGroup:     "world",
				IsDefaultState: len(site.StackedStates) == 0,
				ScenarioId:     r.ScenarioId,
			})
		}
	}

	claimedByKey := map[string]map[string]bool{}
	claimBox := func(key string, edge *stebev1.NavigationTransitionEdge, matched *stebev1.RenderedElementBox) {
		edge.TriggerNodeId = matched.NodeId
		edge.TriggerFramePt = &stebev1.RectPoints{
			X:      matched.FramePt.X,
			Y:      matched.FramePt.Y,
			Width:  matched.FramePt.Width,
			Height: matched.FramePt.Height,
		}
		if claimedByKey[key] == nil {
			claimedByKey[key] = map[string]bool{}
		}
		claimedByKey[key][matched.NodeId] = true
	}

	// Pass 0: bind directly via compiler-supplied control_id (zero guessing).
	// Pass 1: exact text match fallback only when the compiler did not emit a control_id.
	for _, edge := range graph.TransitionEdges {
		key := edge.SourceScreenSiteId + "|" + edge.SourceStateId
		if sc, ok := scenarioForSiteState[key]; ok {
			edge.ScenarioId = sc
		}
		if edge.TriggerFramePt != nil && edge.TriggerFramePt.Width >= 10 && edge.TriggerFramePt.Height >= 10 {
			if edge.TriggerNodeId != "" {
				if claimedByKey[key] == nil {
					claimedByKey[key] = map[string]bool{}
				}
				claimedByKey[key][edge.TriggerNodeId] = true
			}
			continue
		}
		boxes := boxesBySiteState[key]
		if boxes == nil || len(boxes.Elements) == 0 {
			continue
		}
		if edge.TriggerNodeId != "" {
			if matched := matchEdgeTriggerBoxByControlID(edge.TriggerNodeId, boxes.Elements); matched != nil {
				claimBox(key, edge, matched)
				continue
			}
		}
		if matched := matchEdgeTriggerBoxDirect(edge, boxes.Elements); matched != nil {
			claimBox(key, edge, matched)
		}
	}
}

func matchEdgeTriggerBoxByControlID(controlID string, elements []*stebev1.RenderedElementBox) *stebev1.RenderedElementBox {
	for _, el := range elements {
		if el.FramePt == nil || el.FramePt.Width < 1 || el.FramePt.Height < 1 {
			continue
		}
		if el.ControlId == controlID || el.NodeId == controlID {
			return el
		}
	}
	return nil
}

func elementTextMatchesLabel(txt, wanted string) bool {
	if txt == "" || wanted == "" {
		return false
	}
	if txt == wanted {
		return true
	}
	// Match comma-joined SwiftUI composite accessibility labels like "3, Today" or "Reminders, 2".
	if strings.Contains(txt, ",") {
		for _, part := range strings.Split(txt, ",") {
			if strings.TrimSpace(part) == wanted {
				return true
			}
		}
	}
	return false
}

func matchEdgeTriggerBoxDirect(edge *stebev1.NavigationTransitionEdge, elements []*stebev1.RenderedElementBox) *stebev1.RenderedElementBox {
	wantedLabel := strings.ToLower(strings.TrimSpace(edge.HumanLabel))
	wantedAction := strings.ToLower(strings.TrimSpace(humanizeGraphSymbol(edge.ActionName)))

	isToolbarAdd := wantedLabel == "add" || wantedLabel == "plus" || strings.Contains(wantedAction, "new ")
	var fallback *stebev1.RenderedElementBox
	for _, el := range elements {
		if el.FramePt == nil || el.FramePt.Width < 10 || el.FramePt.Height < 10 {
			continue
		}
		txt := strings.ToLower(strings.TrimSpace(el.RenderedText))
		if txt != "" {
			if elementTextMatchesLabel(txt, wantedLabel) || elementTextMatchesLabel(txt, wantedAction) {
				if el.IsInteractive {
					return el
				}
				if fallback == nil {
					fallback = el
				}
			}
			if isToolbarAdd && (txt == "add" || txt == "+" || txt == "plus" || strings.HasPrefix(txt, "new ")) && el.IsInteractive {
				return el
			}
		}
	}
	if fallback != nil {
		return fallback
	}
	return nil
}

func shortGraphSymbol(qname string) string {
	if idx := strings.LastIndex(qname, "."); idx >= 0 {
		return qname[idx+1:]
	}
	return qname
}

func slugifyGraphID(s string) string {
	var b strings.Builder
	prevDash := false
	for _, r := range strings.ToLower(strings.TrimSpace(s)) {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') {
			b.WriteRune(r)
			prevDash = false
		} else if !prevDash && b.Len() > 0 {
			b.WriteByte('-')
			prevDash = true
		}
	}
	res := strings.Trim(b.String(), "-")
	if res == "" {
		return "app"
	}
	return res
}

func humanizeGraphSymbol(name string) string {
	name = strings.TrimSpace(name)
	if name == "" {
		return ""
	}
	name = strings.TrimSuffix(name, "Label")
	name = strings.TrimSuffix(name, "Title")
	var words []string
	var cur []rune
	runes := []rune(name)
	for i, r := range runes {
		if r == '_' || r == '-' || r == '.' {
			if len(cur) > 0 {
				words = append(words, string(cur))
				cur = nil
			}
			continue
		}
		if i > 0 && unicode.IsUpper(r) && len(cur) > 0 {
			prev := runes[i-1]
			nextLower := i+1 < len(runes) && unicode.IsLower(runes[i+1])
			if unicode.IsLower(prev) || unicode.IsDigit(prev) || nextLower {
				words = append(words, string(cur))
				cur = nil
			}
		}
		cur = append(cur, r)
	}
	if len(cur) > 0 {
		words = append(words, string(cur))
	}
	for i, w := range words {
		if len(w) > 0 {
			rs := []rune(w)
			rs[0] = unicode.ToUpper(rs[0])
			words[i] = string(rs)
		}
	}
	return strings.Join(words, " ")
}

func cleanControlLabelExpr(expr string) string {
	s := strings.TrimSpace(expr)
	if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' {
		return s[1 : len(s)-1]
	}
	return humanizeGraphSymbol(shortGraphSymbol(s))
}

func containsString(list []string, target string) bool {
	for _, s := range list {
		if s == target {
			return true
		}
	}
	return false
}
