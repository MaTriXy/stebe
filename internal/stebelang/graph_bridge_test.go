package stebelang

import (
	"testing"

	"github.com/joshp123/stebe/gen/go/stebev1"
	"google.golang.org/protobuf/encoding/protowire"
)

func pbAppendString(b []byte, num protowire.Number, v string) []byte {
	if v == "" {
		return b
	}
	b = protowire.AppendTag(b, num, protowire.BytesType)
	return protowire.AppendString(b, v)
}

func pbAppendUint64(b []byte, num protowire.Number, v uint64) []byte {
	if v == 0 {
		return b
	}
	b = protowire.AppendTag(b, num, protowire.VarintType)
	return protowire.AppendVarint(b, v)
}

func pbAppendBool(b []byte, num protowire.Number, v bool) []byte {
	if !v {
		return b
	}
	b = protowire.AppendTag(b, num, protowire.VarintType)
	return protowire.AppendVarint(b, 1)
}

func pbAppendMsg(b []byte, num protowire.Number, sub []byte) []byte {
	b = protowire.AppendTag(b, num, protowire.BytesType)
	return protowire.AppendBytes(b, sub)
}

func encodeTestCompiledGraphBytes() []byte {
	var root []byte
	root = pbAppendString(root, 1, "SyncUps")
	root = pbAppendString(root, 2, "default")

	// Module
	var mod []byte
	mod = pbAppendString(mod, 1, "SyncUpsFlow")
	mod = pbAppendString(mod, 2, "SyncUpsFlow.stebe")
	mod = pbAppendUint64(mod, 3, 142)
	root = pbAppendMsg(root, 3, mod)

	var sheetMod []byte
	sheetMod = pbAppendString(sheetMod, 1, "SyncUpFormSheet")
	sheetMod = pbAppendString(sheetMod, 2, "SyncUpFormSheet.stebe")
	sheetMod = pbAppendUint64(sheetMod, 3, 60)
	root = pbAppendMsg(root, 3, sheetMod)

	// Components
	var formComp []byte
	formComp = pbAppendString(formComp, 1, "SyncUpFormSheet.SyncUpFormSheet")
	formComp = pbAppendString(formComp, 2, "SyncUpFormSheet")
	formComp = pbAppendBool(formComp, 3, true)
	formComp = pbAppendUint64(formComp, 8, 5)
	root = pbAppendMsg(root, 4, formComp)

	var cardComp []byte
	cardComp = pbAppendString(cardComp, 1, "SyncUpCard.SyncUpThemeCard")
	cardComp = pbAppendString(cardComp, 2, "SyncUpCard")
	cardComp = pbAppendBool(cardComp, 3, true)
	cardComp = pbAppendUint64(cardComp, 8, 12)
	root = pbAppendMsg(root, 4, cardComp)

	// Flow
	var flow []byte
	flow = pbAppendString(flow, 1, "SyncUpsFlow.SyncUpsMainFlow")
	flow = pbAppendString(flow, 2, "SyncUpsFlow")
	flow = pbAppendBool(flow, 3, true)
	flow = pbAppendString(flow, 4, "list")
	for _, st := range []string{"list", "loadingSyncUps", "listLoadError", "detail", "recording"} {
		flow = pbAppendString(flow, 5, st)
	}

	addTrans := func(action, kind string, from []string, target, outcome string, line uint64) {
		var tr []byte
		tr = pbAppendString(tr, 1, action)
		tr = pbAppendString(tr, 2, kind)
		for _, f := range from {
			tr = pbAppendString(tr, 3, f)
		}
		tr = pbAppendString(tr, 4, target)
		tr = pbAppendString(tr, 5, outcome)
		tr = pbAppendUint64(tr, 6, line)
		flow = pbAppendMsg(flow, 6, tr)
	}
	addTrans("openDetail", "push", []string{"list"}, "detail", "", 55)
	addTrans("startMeeting", "push", []string{"detail"}, "recording", "", 64)
	addTrans("openNewSyncUp", "sheet", []string{"list", "listLoadError"}, "SyncUpFormSheet", "", 56)
	addTrans("openEditSyncUp", "sheet", []string{"list", "detail"}, "SyncUpFormSheet", "", 59)
	addTrans("requestDelete", "alert", []string{"detail"}, "deleteConfirm", "", 63)
	addTrans("showSpeechDenied", "event_alert", []string{"detail"}, "speechDenied", "", 65)
	addTrans("reloadSyncUps", "request", []string{"list", "listLoadError"}, "listLoadError", "failed", 51)

	flow = pbAppendString(flow, 7, "SyncUpCard.SyncUpThemeCard")
	flow = pbAppendString(flow, 8, "DesignSystem.rowLabel")
	flow = pbAppendUint64(flow, 9, 14)

	var wc []byte
	wc = pbAppendString(wc, 1, "detail")
	wc = pbAppendString(wc, 2, "Button")
	wc = pbAppendString(wc, 3, "SyncCopy.deleteLabel")
	wc = pbAppendString(wc, 4, "requestDelete")
	wc = pbAppendString(wc, 6, "alert")
	wc = pbAppendString(wc, 7, "deleteConfirm")
	wc = pbAppendUint64(wc, 8, 121)
	wc = pbAppendString(wc, 9, "ctrl.detail.delete")
	wc = pbAppendString(wc, 10, "model.canDelete")
	wc = pbAppendString(wc, 11, "selectedSyncUp.id")
	wc = pbAppendString(wc, 12, "model.isBusy")
	flow = pbAppendMsg(flow, 10, wc)

	root = pbAppendMsg(root, 5, flow)

	// Role
	var role []byte
	role = pbAppendString(role, 1, "DesignSystem.rowLabel")
	role = pbAppendString(role, 2, "body")
	role = pbAppendUint64(role, 4, 17)
	root = pbAppendMsg(root, 6, role)

	// Worlds
	var w1 []byte
	w1 = pbAppendString(w1, 1, "defaultWorld")
	w1 = pbAppendString(w1, 2, "SyncUpsStore.sampleStore")
	root = pbAppendMsg(root, 7, w1)

	// CompiledJourney with resolved_steps, display_title, and start_screen_site_id
	var step1 []byte
	step1 = pbAppendString(step1, 1, "SyncUpsMainFlow.list")
	step1 = pbAppendString(step1, 2, "defaultWorld")
	step1 = pbAppendString(step1, 3, "openDetail")
	step1 = pbAppendString(step1, 4, "Design Sync")
	step1 = pbAppendString(step1, 5, "ctrl.list.openDetail")
	step1 = pbAppendString(step1, 6, "SyncUpsMainFlow.detail")
	step1 = pbAppendString(step1, 7, "defaultWorld")
	step1 = pbAppendString(step1, 9, "Opened Engineering detail")

	var step2 []byte
	step2 = pbAppendString(step2, 1, "SyncUpsMainFlow.detail")
	step2 = pbAppendString(step2, 2, "defaultWorld")
	step2 = pbAppendString(step2, 3, "openEditSyncUp")
	step2 = pbAppendString(step2, 4, "Edit")
	step2 = pbAppendString(step2, 5, "ctrl.detail.edit")
	step2 = pbAppendString(step2, 6, "SyncUpsMainFlow.sheet.openEditSyncUp")
	step2 = pbAppendString(step2, 7, "defaultWorld")
	step2 = pbAppendString(step2, 9, "Editing Engineering draft")

	var journey []byte
	journey = pbAppendString(journey, 1, "editSyncUpJourney")
	journey = pbAppendString(journey, 3, "defaultWorld")
	journey = pbAppendString(journey, 4, "openDetail")
	journey = pbAppendString(journey, 4, "openEditSyncUp")
	journey = pbAppendMsg(journey, 5, step1)
	journey = pbAppendMsg(journey, 5, step2)
	journey = pbAppendString(journey, 6, "Edit Sync-Up")
	journey = pbAppendString(journey, 7, "SyncUpsMainFlow.list")
	root = pbAppendMsg(root, 8, journey)

	root = pbAppendString(root, 12, "SyncUpsFlow.SyncUpsMainFlow")

	var sbScreen []byte
	sbScreen = pbAppendString(sbScreen, 1, "SyncUpsMainFlow.sheet.openEditSyncUp")
	sbScreen = pbAppendString(sbScreen, 2, "SyncUpsFlow.SyncUpsMainFlow")
	sbScreen = pbAppendString(sbScreen, 3, "SyncUpsMainFlow")
	sbScreen = pbAppendString(sbScreen, 4, "openEditSyncUp")
	sbScreen = pbAppendString(sbScreen, 5, "modal_sheet")
	sbScreen = pbAppendString(sbScreen, 6, "Edit Sync-Up")
	sbScreen = pbAppendString(sbScreen, 7, "SyncUpFormSheet")
	sbScreen = pbAppendBool(sbScreen, 10, true)
	sbScreen = pbAppendUint64(sbScreen, 11, 5)
	sbScreen = pbAppendString(sbScreen, 12, "SyncUpFormSheet")
	root = pbAppendMsg(root, 14, sbScreen)

	return root
}

func TestDecodeAndTranslateCompiledGraphContract(t *testing.T) {
	raw := encodeTestCompiledGraphBytes()
	cg, err := DecodeCompiledGraph(raw)
	if err != nil {
		t.Fatalf("DecodeCompiledGraph failed: %v", err)
	}
	if cg.AppName != "SyncUps" || len(cg.Flows) != 1 || len(cg.Worlds) != 1 {
		t.Fatalf("unexpected decoded graph: app=%q flows=%d worlds=%d", cg.AppName, len(cg.Flows), len(cg.Worlds))
	}
	if len(cg.Flows[0].WiredControls) != 1 {
		t.Fatalf("expected 1 wired control, got %d", len(cg.Flows[0].WiredControls))
	}
	wc := cg.Flows[0].WiredControls[0]
	if wc.ControlID != "ctrl.detail.delete" || wc.GuardExpr != "model.canDelete" || wc.RecordBinding != "selectedSyncUp.id" || wc.DisabledExpr != "model.isBusy" {
		t.Fatalf("unexpected decoded wired control metadata: %+v", wc)
	}
	if len(cg.StoryboardScreens) != 1 || cg.StoryboardScreens[0].ExpectedTextCount != 5 || len(cg.StoryboardScreens[0].ExpectedComponents) != 1 || cg.StoryboardScreens[0].ExpectedComponents[0] != "SyncUpFormSheet" {
		t.Fatalf("unexpected decoded storyboard screen expectations: %+v", cg.StoryboardScreens)
	}
	if len(cg.Journeys) != 1 || len(cg.Journeys[0].ResolvedSteps) != 2 || cg.Journeys[0].ResolvedSteps[0].StateSummary != "Opened Engineering detail" {
		t.Fatalf("unexpected decoded journeys: %+v", cg.Journeys)
	}

	graph, scenarios := BuildScreenGraphFromCompiled(cg, "/tmp/syncups", "deadbeef1234", "b-test-1", 1700000000000, false)
	if graph.AppDisplayName != "SyncUps" {
		t.Fatalf("AppDisplayName = %q, want SyncUps", graph.AppDisplayName)
	}
	if graph.EntryScreenSiteId != "SyncUpsMainFlow.list" {
		t.Fatalf("EntryScreenSiteId = %q, want SyncUpsMainFlow.list", graph.EntryScreenSiteId)
	}
	if graph.LayoutAuditPbPath != "layout_audit.pb" {
		t.Fatalf("LayoutAuditPbPath = %q, want layout_audit.pb", graph.LayoutAuditPbPath)
	}
	if len(graph.Journeys) != 1 {
		t.Fatalf("expected 1 compiled journey record, got %d", len(graph.Journeys))
	}
	jr := graph.Journeys[0]
	if jr.JourneyId != "editSyncUpJourney" || jr.DisplayTitle != "Edit Sync-Up" || jr.StartScreenSiteId != "SyncUpsMainFlow.list" || len(jr.Steps) != 2 {
		t.Fatalf("unexpected compiled journey record: %+v", jr)
	}
	if jr.Steps[0].ControlId != "ctrl.list.openDetail" || jr.Steps[1].TargetScreenSiteId != "SyncUpsMainFlow.sheet.openEditSyncUp" {
		t.Fatalf("unexpected journey steps: %+v", jr.Steps)
	}
	if scenarios.DefaultScenarioId != "defaultWorld" || len(scenarios.Scenarios) != 1 {
		t.Fatalf("unexpected scenario manifest: default=%q count=%d", scenarios.DefaultScenarioId, len(scenarios.Scenarios))
	}
	if len(graph.Regions) != 1 || graph.Regions[0].RegionId != "SyncUpsMainFlow" {
		t.Fatalf("unexpected regions: %+v", graph.Regions)
	}
	if len(graph.NamedFlows) != 1 || graph.NamedFlows[0].FlowId != "SyncUpsMainFlow" {
		t.Fatalf("unexpected named flows: %+v", graph.NamedFlows)
	}

	siteMap := map[string]*stebev1.ScreenSiteDefinition{}
	for _, s := range graph.ScreenSites {
		siteMap[s.ScreenSiteId] = s
	}

	wantSites := map[string]string{
		"SyncUpsMainFlow.list":                 "root_screen",
		"SyncUpsMainFlow.loadingSyncUps":       "root_screen",
		"SyncUpsMainFlow.listLoadError":        "root_screen",
		"SyncUpsMainFlow.detail":               "pushed_detail",
		"SyncUpsMainFlow.recording":            "pushed_detail",
		"SyncUpsMainFlow.sheet.openNewSyncUp":  "modal_sheet",
		"SyncUpsMainFlow.sheet.openEditSyncUp": "modal_sheet",
		"SyncUpsMainFlow.alert.deleteConfirm":  "modal_sheet",
		"SyncUpsMainFlow.alert.speechDenied":   "modal_sheet",
	}
	for id, wantKind := range wantSites {
		site, ok := siteMap[id]
		if !ok {
			t.Fatalf("missing expected screenSiteId %q in graph", id)
		}
		if site.PresentationKind != wantKind {
			t.Fatalf("site %q presentation_kind = %q, want %q", id, site.PresentationKind, wantKind)
		}
		if len(site.StackedStates) != 1 || site.StackedStates[0].StateId != "defaultWorld" {
			t.Fatalf("site %q stacked states = %+v, want [defaultWorld]", id, site.StackedStates)
		}
	}

	// Verify SyncUpFormSheet is marked shared across openNewSyncUp and openEditSyncUp sheets.
	foundSharedForm := false
	for _, c := range graph.ReusableComponents {
		if c.ComponentName == "SyncUpFormSheet" {
			foundSharedForm = c.IsSharedAcrossScreens && len(c.UsedInScreenSiteIds) == 2
		}
	}
	if !foundSharedForm {
		t.Fatalf("expected SyncUpFormSheet to be tracked as shared across 2 sheet sites: %+v", graph.ReusableComponents)
	}

	// Verify TransitionEdges wire detail -> alert.deleteConfirm with cleaned wired-control label "Delete".
	foundDeleteEdge := false
	for _, e := range graph.TransitionEdges {
		if e.SourceScreenSiteId == "SyncUpsMainFlow.detail" &&
			e.TargetScreenSiteId == "SyncUpsMainFlow.alert.deleteConfirm" &&
			e.SourceStateId == "defaultWorld" &&
			e.TargetStateId == "defaultWorld" {
			foundDeleteEdge = true
			if e.HumanLabel != "Delete" {
				t.Fatalf("delete edge HumanLabel = %q, want Delete", e.HumanLabel)
			}
		}
	}
	if !foundDeleteEdge {
		t.Fatalf("missing transition edge detail -> alert.deleteConfirm")
	}

	// Verify ReconcileGraphWithRenderedArtifacts binds TriggerFramePt from rendered element boxes.
	refs := []*stebev1.RenderedScreenFragmentRef{
		{
			ScreenSiteId:       "SyncUpsMainFlow.detail",
			StateId:            "defaultWorld",
			DeviceProfileId:    "iphone-17-pro",
			Appearance:         "light",
			DynamicTypeSize:    "default",
			ScenarioId:         "defaultWorld",
			ReferencePngPath:   "renders/SyncUpsMainFlow.detail__defaultWorld.reference.png",
			ElementBoxesPbPath: "renders/SyncUpsMainFlow.detail__defaultWorld.element_boxes.pb",
		},
	}
	boxes := map[string]*stebev1.RenderedScreenElementBoxes{
		"SyncUpsMainFlow.detail|defaultWorld": {
			ScreenSiteId: "SyncUpsMainFlow.detail",
			StateId:      "defaultWorld",
			Elements: []*stebev1.RenderedElementBox{
				{
					NodeId:        "delete-btn",
					ControlId:     "ctrl.detail.delete",
					RenderedText:  "Remove Item",
					IsInteractive: true,
					FramePt:       &stebev1.RectPoints{X: 20, Y: 620, Width: 362, Height: 48},
				},
			},
		},
	}
	ReconcileGraphWithRenderedArtifacts(graph, scenarios, refs, boxes)

	var matchedTrigger *stebev1.RectPoints
	for _, e := range graph.TransitionEdges {
		if e.SourceScreenSiteId == "SyncUpsMainFlow.detail" && e.TargetScreenSiteId == "SyncUpsMainFlow.alert.deleteConfirm" {
			matchedTrigger = e.TriggerFramePt
		}
	}
	if matchedTrigger == nil || matchedTrigger.Y != 620 || matchedTrigger.Height != 48 {
		t.Fatalf("expected delete edge TriggerFramePt to bind directly via control_id, got %+v", matchedTrigger)
	}
}

func TestJourneyStepPNGWiringAndHonestOverallCoverageStatus(t *testing.T) {
	cg, err := DecodeCompiledGraph(encodeTestCompiledGraphBytes())
	if err != nil {
		t.Fatalf("DecodeCompiledGraph failed: %v", err)
	}

	// 1. renderSkipped=true must report DECLARED_IN_SOURCE_CODE (never EXHAUSTIVELY_CHECKED).
	skippedGraph, _ := BuildScreenGraphFromCompiled(cg, "/tmp/syncups", "deadbeef1234", "b-skip", 1700000000000, true)
	if skippedGraph.OverallCoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_DECLARED_IN_SOURCE_CODE {
		t.Fatalf("renderSkipped OverallCoverageStatus = %v, want DECLARED_IN_SOURCE_CODE", skippedGraph.OverallCoverageStatus)
	}

	// 2. Non-skipped graph with external event unverified_sites must report PARTIALLY_CHECKED_WITHIN_LIMIT.
	graph, scenarios := BuildScreenGraphFromCompiled(cg, "/tmp/syncups", "deadbeef1234", "b-run", 1700000000000, false)
	if len(graph.UnverifiedSites) == 0 {
		t.Fatalf("expected showSpeechDenied external event to populate UnverifiedSites")
	}
	if graph.OverallCoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT {
		t.Fatalf("OverallCoverageStatus with unverified sites = %v, want PARTIALLY_CHECKED_WITHIN_LIMIT", graph.OverallCoverageStatus)
	}

	// 3. Reconciling journey.<name>.step_<k> renders wires PNG paths directly onto CompiledJourneyRecord
	//    without duplicating phone nodes in graph.ScreenSites or graph.RenderedFragments.
	origSiteCount := len(graph.ScreenSites)
	refs := []*stebev1.RenderedScreenFragmentRef{
		{
			ScreenSiteId:     "SyncUpsMainFlow.list",
			StateId:          "defaultWorld",
			DeviceProfileId:  "iphone-17-pro",
			Appearance:       "light",
			DynamicTypeSize:  "default",
			ScenarioId:       "defaultWorld",
			ReferencePngPath: "renders/SyncUpsMainFlow.list.reference.png",
		},
		{
			ScreenSiteId:     "journey.editSyncUpJourney.start",
			StateId:          "defaultWorld",
			DeviceProfileId:  "iphone-17-pro",
			Appearance:       "light",
			DynamicTypeSize:  "default",
			ScenarioId:       "defaultWorld",
			ReferencePngPath: "renders/journey.editSyncUpJourney.start.reference.png",
		},
		{
			ScreenSiteId:     "journey.editSyncUpJourney.step_0",
			StateId:          "defaultWorld",
			DeviceProfileId:  "iphone-17-pro",
			Appearance:       "light",
			DynamicTypeSize:  "default",
			ScenarioId:       "defaultWorld",
			ReferencePngPath: "renders/journey.editSyncUpJourney.step_0.reference.png",
		},
		{
			ScreenSiteId:     "journey.editSyncUpJourney.step_1",
			StateId:          "defaultWorld",
			DeviceProfileId:  "iphone-17-pro",
			Appearance:       "light",
			DynamicTypeSize:  "default",
			ScenarioId:       "defaultWorld",
			ReferencePngPath: "renders/journey.editSyncUpJourney.step_1.reference.png",
		},
	}
	ReconcileGraphWithRenderedArtifacts(graph, scenarios, refs, nil)

	if len(graph.ScreenSites) != origSiteCount {
		t.Fatalf("journey step renders polluted ScreenSites: got %d, want %d", len(graph.ScreenSites), origSiteCount)
	}
	for _, s := range graph.ScreenSites {
		if s.ScreenSiteId == "journey.editSyncUpJourney.start" || s.ScreenSiteId == "journey.editSyncUpJourney.step_0" {
			t.Fatalf("journey step leaked into ScreenSites: %+v", s)
		}
	}
	if len(graph.RenderedFragments) != 1 || graph.RenderedFragments[0].ScreenSiteId != "SyncUpsMainFlow.list" {
		t.Fatalf("journey steps leaked into RenderedFragments: %+v", graph.RenderedFragments)
	}

	jr := graph.Journeys[0]
	if jr.StartRenderedPngPath != "renders/journey.editSyncUpJourney.start.reference.png" {
		t.Fatalf("StartRenderedPngPath = %q, want start PNG", jr.StartRenderedPngPath)
	}
	if jr.Steps[0].RenderedPngPath != "renders/journey.editSyncUpJourney.step_0.reference.png" {
		t.Fatalf("Steps[0].RenderedPngPath = %q, want step_0 PNG", jr.Steps[0].RenderedPngPath)
	}
	if jr.Steps[0].StateSummary != "Opened Engineering detail" {
		t.Fatalf("Steps[0].StateSummary = %q, want Opened Engineering detail", jr.Steps[0].StateSummary)
	}
	if jr.Steps[1].RenderedPngPath != "renders/journey.editSyncUpJourney.step_1.reference.png" {
		t.Fatalf("Steps[1].RenderedPngPath = %q, want step_1 PNG", jr.Steps[1].RenderedPngPath)
	}

	// 4. ApplyLayoutAuditCoverage refuses EXHAUSTIVELY_CHECKED when any screen is INCOMPLETE/BLIND,
	//    and awards EXHAUSTIVELY_CHECKED only when all screens are COMPLETE and UnverifiedSites is empty.
	cleanGraph := &stebev1.ApplicationScreenGraph{
		ScreenSites: []*stebev1.ScreenSiteDefinition{
			{ScreenSiteId: "Flow.list", CoverageStatus: stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED},
			{ScreenSiteId: "Flow.detail", CoverageStatus: stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED},
		},
		NamedFlows: []*stebev1.NamedUserFlow{
			{FlowId: "Flow", OrderedScreenSiteIds: []string{"Flow.list", "Flow.detail"}},
		},
	}

	ApplyLayoutAuditCoverage(cleanGraph, &stebev1.LayoutAuditReport{
		TotalScreens:    2,
		IncompleteCount: 1,
		Screens: []*stebev1.ScreenLayoutAudit{
			{ScreenSiteId: "Flow.list", CoverageStatus: stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_COMPLETE},
			{ScreenSiteId: "Flow.detail", CoverageStatus: stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_INCOMPLETE},
		},
	}, false)
	if cleanGraph.OverallCoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_PARTIALLY_CHECKED_WITHIN_LIMIT {
		t.Fatalf("expected PARTIALLY_CHECKED_WITHIN_LIMIT with INCOMPLETE screen, got %v", cleanGraph.OverallCoverageStatus)
	}

	ApplyLayoutAuditCoverage(cleanGraph, &stebev1.LayoutAuditReport{
		TotalScreens: 2,
		Screens: []*stebev1.ScreenLayoutAudit{
			{ScreenSiteId: "Flow.list", CoverageStatus: stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_COMPLETE},
			{ScreenSiteId: "Flow.detail", CoverageStatus: stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_COMPLETE},
		},
	}, false)
	if cleanGraph.OverallCoverageStatus != stebev1.GraphCoverageStatus_GRAPH_COVERAGE_STATUS_EXHAUSTIVELY_CHECKED {
		t.Fatalf("expected EXHAUSTIVELY_CHECKED when all screens COMPLETE and zero unverified sites, got %v", cleanGraph.OverallCoverageStatus)
	}
}
