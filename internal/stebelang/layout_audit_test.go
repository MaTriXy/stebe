package stebelang

import (
	"encoding/json"
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"

	"github.com/joshp123/stebe/gen/go/stebev1"
	"google.golang.org/protobuf/proto"
)

func writeAuditTestPNG(t *testing.T, path string) {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 402, 874))
	for y := 0; y < 874; y++ {
		for x := 0; x < 402; x++ {
			img.SetRGBA(x, y, color.RGBA{R: 245, G: 245, B: 247, A: 255})
		}
	}
	f, err := os.Create(path)
	if err != nil {
		t.Fatalf("create %s: %v", path, err)
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		t.Fatalf("encode %s: %v", path, err)
	}
}

func runSingleScreenAuditFixture(t *testing.T, boxesPayload map[string]any) (*stebev1.LayoutAuditReport, error) {
	return runSingleScreenAuditFixtureWithExpected(t, boxesPayload, nil)
}

func runSingleScreenAuditFixtureWithExpected(t *testing.T, boxesPayload map[string]any, expected []ExpectedScreenAudit) (*stebev1.LayoutAuditReport, error) {
	t.Helper()
	root := t.TempDir()
	rendersDir := filepath.Join(root, "renders")
	outDir := filepath.Join(root, "out")
	if err := os.MkdirAll(rendersDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		t.Fatal(err)
	}

	stem := "DemoFlow.screen__defaultWorld__iphone-17-pro__light__default__defaultWorld"
	writeAuditTestPNG(t, filepath.Join(rendersDir, stem+".reference.png"))

	boxBytes, err := json.MarshalIndent(boxesPayload, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(rendersDir, stem+".element_boxes.json"), boxBytes, 0o644); err != nil {
		t.Fatal(err)
	}

	manifest := []map[string]any{
		{
			"screen_site_id":          "DemoFlow.screen",
			"state_id":                "defaultWorld",
			"device_profile_id":       "iphone-17-pro",
			"appearance":              "light",
			"dynamic_type_size":       "default",
			"scenario_id":             "defaultWorld",
			"element_boxes_json_path": stem + ".element_boxes.json",
			"reference_png_path":      stem + ".reference.png",
		},
	}
	manifestBytes, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(rendersDir, "render_manifest.json"), manifestBytes, 0o644); err != nil {
		t.Fatal(err)
	}

	report, runErr := InspectLayoutWithExpected(rendersDir, outDir, "b-audit-test", expected)

	pbBytes, readErr := os.ReadFile(filepath.Join(outDir, "layout_audit.pb"))
	if readErr != nil {
		t.Fatalf("expected layout_audit.pb to be written even on audit failure: %v (runErr=%v)", readErr, runErr)
	}
	var decoded stebev1.LayoutAuditReport
	if err := proto.Unmarshal(pbBytes, &decoded); err != nil {
		t.Fatalf("unmarshal layout_audit.pb: %v", err)
	}
	if report != nil && decoded.BuildId != "b-audit-test" {
		t.Fatalf("decoded BuildId = %q, want b-audit-test", decoded.BuildId)
	}
	return &decoded, runErr
}

func hasFindingCode(screen *stebev1.ScreenLayoutAudit, code string, severity stebev1.AuditSeverity) bool {
	for _, f := range screen.Findings {
		if f.Code == code && (severity == stebev1.AuditSeverity_AUDIT_SEVERITY_UNSPECIFIED || f.Severity == severity) {
			return true
		}
	}
	return false
}

func TestLayoutAuditRejectsBlindCaptures(t *testing.T) {
	t.Run("text_layout_captured false fails E_CAPTURE_BLIND", func(t *testing.T) {
		report, err := runSingleScreenAuditFixture(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": false,
			"expected_text_count":  2,
			"observed_text_count":  0,
			"elements":             []any{},
		})
		if err == nil {
			t.Fatalf("expected blind capture to fail optical audit")
		}
		if report.IncompleteCount != 1 || len(report.Screens) != 1 {
			t.Fatalf("expected 1 incomplete/blind screen, got %+v", report)
		}
		sc := report.Screens[0]
		if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_BLIND {
			t.Fatalf("CoverageStatus = %v, want BLIND", sc.CoverageStatus)
		}
		if !hasFindingCode(sc, "E_CAPTURE_BLIND", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected E_CAPTURE_BLIND error finding, got %+v", sc.Findings)
		}
	})

	t.Run("observed less than expected marks INCOMPLETE and fails E_CAPTURE_BLIND", func(t *testing.T) {
		report, err := runSingleScreenAuditFixture(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  5,
			"observed_text_count":  1,
			"elements": []any{
				map[string]any{
					"node_id":           "t1",
					"frame_pt":          map[string]any{"x": 20, "y": 100, "width": 120, "height": 22},
					"rendered_text":     "Header",
					"font_size_pt":      17,
					"is_text_truncated": false,
				},
			},
		})
		if err == nil {
			t.Fatalf("expected incomplete capture to fail optical audit")
		}
		sc := report.Screens[0]
		if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_INCOMPLETE {
			t.Fatalf("CoverageStatus = %v, want INCOMPLETE", sc.CoverageStatus)
		}
		if !hasFindingCode(sc, "E_CAPTURE_BLIND", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected E_CAPTURE_BLIND finding, got %+v", sc.Findings)
		}
	})
}

func TestLayoutAuditScrollClearanceAndBarOverlap(t *testing.T) {
	// Scrollable ReminderRow#7 overlaps UITabBar at step 0, clears at step 1 -> OK_SCROLLABLE_CLEARED (not an error).
	// PinnedBottomButton overlaps UITabBar at BOTH step 0 and step 1 -> BAR_OVERLAP error!
	report, err := runSingleScreenAuditFixture(t, map[string]any{
		"screen_site_id":       "DemoFlow.screen",
		"state_id":             "defaultWorld",
		"device_profile_id":    "iphone-17-pro",
		"appearance":           "light",
		"dynamic_type_size":    "default",
		"scenario_id":          "defaultWorld",
		"logical_width_pt":     402,
		"logical_height_pt":    874,
		"text_layout_captured": true,
		"expected_text_count":  2,
		"observed_text_count":  2,
		"fixed_chrome_rects_pt": []any{
			map[string]any{"x": 0, "y": 791, "width": 402, "height": 83},
		},
		"scroll_regions": []any{
			map[string]any{
				"scroll_id":         "scroll-0",
				"viewport_frame_pt": map[string]any{"x": 0, "y": 120, "width": 402, "height": 754},
				"content_width_pt":  402,
				"content_height_pt": 1500,
				"max_offset_y_pt":   600,
			},
		},
		"component_instances": []any{
			map[string]any{
				"instance_id":       "ReminderRow#7",
				"component_name":    "ReminderRow",
				"frame_pt":          map[string]any{"x": 20, "y": 810, "width": 362, "height": 44},
				"scroll_step_index": 0,
			},
			map[string]any{
				"instance_id":       "ReminderRow#7",
				"component_name":    "ReminderRow",
				"frame_pt":          map[string]any{"x": 20, "y": 335, "width": 362, "height": 44},
				"scroll_step_index": 1,
			},
			map[string]any{
				"instance_id":       "PinnedBottomButton",
				"component_name":    "PinnedBottomButton",
				"frame_pt":          map[string]any{"x": 119, "y": 808, "width": 164, "height": 44},
				"scroll_step_index": 0,
			},
			map[string]any{
				"instance_id":       "PinnedBottomButton",
				"component_name":    "PinnedBottomButton",
				"frame_pt":          map[string]any{"x": 119, "y": 808, "width": 164, "height": 44},
				"scroll_step_index": 1,
			},
		},
		"elements": []any{
			map[string]any{
				"node_id":               "row7-text",
				"component_instance_id": "ReminderRow#7",
				"frame_pt":              map[string]any{"x": 20, "y": 818, "width": 84, "height": 22},
				"rendered_text":         "Buy milk",
				"font_size_pt":          17,
				"is_text_truncated":     false,
			},
			map[string]any{
				"node_id":               "pinned-btn",
				"component_instance_id": "PinnedBottomButton",
				"frame_pt":              map[string]any{"x": 220, "y": 808, "width": 164, "height": 44},
				"rendered_text":         "Pinned",
				"font_size_pt":          17,
				"is_interactive":        true,
				"is_text_truncated":     false,
			},
		},
	})
	if err == nil {
		t.Fatalf("expected PinnedBottomButton BAR_OVERLAP to fail audit")
	}
	sc := report.Screens[0]
	var barFindings []*stebev1.OpticalAuditFinding
	for _, f := range sc.Findings {
		if f.Code == "BAR_OVERLAP" {
			barFindings = append(barFindings, f)
		}
	}
	if len(barFindings) != 1 {
		t.Fatalf("expected exactly 1 BAR_OVERLAP finding (PinnedBottomButton only; ReminderRow#7 cleared), got %+v", barFindings)
	}
	if barFindings[0].AffectedComponentName != "PinnedBottomButton" || barFindings[0].ScrollStepIndex != 1 {
		t.Fatalf("unexpected BAR_OVERLAP finding: %+v", barFindings[0])
	}
}

func TestLayoutAuditTruncationClippingAndNativeChromeExemptions(t *testing.T) {
	t.Run("flags both TEXT_TRUNCATED and TEXT_CLIPPED", func(t *testing.T) {
		report, err := runSingleScreenAuditFixture(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  2,
			"observed_text_count":  2,
			"elements": []any{
				map[string]any{
					"node_id":                 "trunc-label",
					"frame_pt":                map[string]any{"x": 20, "y": 140, "width": 60, "height": 20},
					"rendered_text":           "IntentionallyTruncated",
					"intrinsic_text_width_pt": 180,
					"font_size_pt":            17,
					"is_text_truncated":       true,
					"is_clipped":              false,
				},
				map[string]any{
					"node_id":                 "clipped-emoji",
					"frame_pt":                map[string]any{"x": 20, "y": 180, "width": 8, "height": 20},
					"rendered_text":           "👨‍👩‍👧‍👦",
					"intrinsic_text_width_pt": 23,
					"font_size_pt":            17,
					"is_text_truncated":       false,
					"is_clipped":              true,
				},
			},
		})
		if err == nil {
			t.Fatalf("expected TEXT_TRUNCATED and TEXT_CLIPPED to fail audit")
		}
		sc := report.Screens[0]
		if !hasFindingCode(sc, "TEXT_TRUNCATED", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("missing TEXT_TRUNCATED error: %+v", sc.Findings)
		}
		if !hasFindingCode(sc, "TEXT_CLIPPED", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("missing TEXT_CLIPPED error: %+v", sc.Findings)
		}
	})

	t.Run("native iOS 27.2 back button and UIDatePicker inline field produce zero false positives", func(t *testing.T) {
		report, err := runSingleScreenAuditFixture(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  4,
			"observed_text_count":  4,
			"elements": []any{
				// Native iOS 27.2 '<' back button (smaller than 44pt inner glyph)
				map[string]any{
					"node_id":              "nav-back",
					"frame_pt":             map[string]any{"x": 16, "y": 64, "width": 24, "height": 24},
					"swift_component_name": "_UINavigationBarBackIndicatorView",
					"rendered_text":        "<",
					"is_interactive":       true,
				},
				// 3 clean form labels aligned on x=36pt rail
				map[string]any{
					"node_id":       "lbl-1",
					"frame_pt":      map[string]any{"x": 36, "y": 140, "width": 120, "height": 22},
					"rendered_text": "Title",
					"font_size_pt":  17,
				},
				map[string]any{
					"node_id":       "lbl-2",
					"frame_pt":      map[string]any{"x": 36, "y": 190, "width": 120, "height": 22},
					"rendered_text": "Date",
					"font_size_pt":  17,
				},
				map[string]any{
					"node_id":       "lbl-3",
					"frame_pt":      map[string]any{"x": 36, "y": 240, "width": 120, "height": 22},
					"rendered_text": "Notes",
					"font_size_pt":  17,
				},
				// Native UIDatePicker inline pill slightly offset (x=41, 5pt off x=36 rail -> would trigger RAIL_DRIFT if not exempted!)
				map[string]any{
					"node_id":              "dp-host",
					"frame_pt":             map[string]any{"x": 40, "y": 290, "width": 140, "height": 34},
					"swift_component_name": "_UIDatePickerIOSCompactView",
					"is_interactive":       true,
				},
				map[string]any{
					"node_id":              "dp-val",
					"parent_node_id":       "dp-host",
					"frame_pt":             map[string]any{"x": 41, "y": 296, "width": 96, "height": 22},
					"swift_component_name": "_UIDatePickerCompactDateLabel",
					"rendered_text":        "26 Dec 2026",
					"font_size_pt":         17,
					"is_interactive":       true,
				},
			},
		})
		if err != nil {
			t.Fatalf("expected clean audit with native back button & UIDatePicker, got err=%v findings=%+v", err, report.Screens[0].Findings)
		}
		sc := report.Screens[0]
		if len(sc.Findings) != 0 {
			t.Fatalf("expected 0 false-positive findings, got %+v", sc.Findings)
		}
		if len(sc.Rails) != 1 || sc.Rails[0].XPt != 36 || sc.Rails[0].MemberCount != 3 || len(sc.Rails[0].MemberNodeIds) != 3 {
			t.Fatalf("unexpected rails: %+v", sc.Rails)
		}
	})
}

func TestLayoutAuditIndependentExpectationsAndAntiSpoofing(t *testing.T) {
	t.Run("removing 1 expected screen from render_manifest fails E_MISSING_CAPTURE", func(t *testing.T) {
		expected := []ExpectedScreenAudit{
			{ScreenSiteID: "DemoFlow.screen", ExpectedTextCount: 1},
			{ScreenSiteID: "DemoFlow.detail", ExpectedTextCount: 3},
		}
		report, err := runSingleScreenAuditFixtureWithExpected(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  1,
			"observed_text_count":  1,
			"elements": []any{
				map[string]any{
					"node_id":       "t1",
					"frame_pt":      map[string]any{"x": 20, "y": 100, "width": 120, "height": 22},
					"rendered_text": "Home",
					"font_size_pt":  17,
				},
			},
		}, expected)
		if err == nil {
			t.Fatalf("expected missing screen DemoFlow.detail to fail optical audit")
		}
		var missingScreen *stebev1.ScreenLayoutAudit
		for _, sc := range report.Screens {
			if sc.ScreenSiteId == "DemoFlow.detail" {
				missingScreen = sc
			}
		}
		if missingScreen == nil {
			t.Fatalf("expected synthetic BLIND audit entry for missing screen DemoFlow.detail, got %+v", report.Screens)
		}
		if missingScreen.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_BLIND {
			t.Fatalf("missingScreen.CoverageStatus = %v, want BLIND", missingScreen.CoverageStatus)
		}
		if !hasFindingCode(missingScreen, "E_MISSING_CAPTURE", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected E_MISSING_CAPTURE error on DemoFlow.detail, got %+v", missingScreen.Findings)
		}
	})

	t.Run("zero-byte reference PNG in render_manifest fails E_MISSING_CAPTURE", func(t *testing.T) {
		root := t.TempDir()
		rendersDir := filepath.Join(root, "renders")
		outDir := filepath.Join(root, "out")
		if err := os.MkdirAll(rendersDir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.MkdirAll(outDir, 0o755); err != nil {
			t.Fatal(err)
		}
		stem := "DemoFlow.screen__defaultWorld__iphone-17-pro__light__default__defaultWorld"
		if err := os.WriteFile(filepath.Join(rendersDir, stem+".reference.png"), nil, 0o644); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(rendersDir, stem+".element_boxes.json"), []byte(`{"screen_site_id":"DemoFlow.screen","logical_width_pt":402,"logical_height_pt":874,"elements":[{"node_id":"t1","frame_pt":{"x":20,"y":100,"width":100,"height":20},"rendered_text":"Home"}]}`), 0o644); err != nil {
			t.Fatal(err)
		}
		manifest := `[{"screen_site_id":"DemoFlow.screen","state_id":"defaultWorld","device_profile_id":"iphone-17-pro","appearance":"light","dynamic_type_size":"default","scenario_id":"defaultWorld","element_boxes_json_path":"` + stem + `.element_boxes.json","reference_png_path":"` + stem + `.reference.png"}]`
		if err := os.WriteFile(filepath.Join(rendersDir, "render_manifest.json"), []byte(manifest), 0o644); err != nil {
			t.Fatal(err)
		}
		report, err := InspectLayoutWithExpected(rendersDir, outDir, "b-empty-png", []ExpectedScreenAudit{
			{ScreenSiteID: "DemoFlow.screen", ExpectedTextCount: 1},
		})
		if err == nil {
			t.Fatalf("expected 0-byte PNG to fail audit with E_MISSING_CAPTURE")
		}
		if report == nil || len(report.Screens) != 1 || !hasFindingCode(report.Screens[0], "E_MISSING_CAPTURE", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected E_MISSING_CAPTURE error for 0-byte PNG, got %+v", report)
		}
	})

	t.Run("deleting all elements while spoofing observed_text_count=17 fails E_CAPTURE_BLIND", func(t *testing.T) {
		expected := []ExpectedScreenAudit{
			{ScreenSiteID: "DemoFlow.screen", ExpectedTextCount: 4},
		}
		report, err := runSingleScreenAuditFixtureWithExpected(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  17,
			"observed_text_count":  17,
			"elements":             []any{},
		}, expected)
		if err == nil {
			t.Fatalf("expected spoofed observed_text_count=17 with empty elements[] to fail audit")
		}
		sc := report.Screens[0]
		if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_BLIND {
			t.Fatalf("CoverageStatus = %v, want BLIND", sc.CoverageStatus)
		}
		if !hasFindingCode(sc, "E_CAPTURE_BLIND", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected E_CAPTURE_BLIND error finding, got %+v", sc.Findings)
		}
	})

	t.Run("placeholder SwiftUI.Text entries mark coverage INCOMPLETE never COMPLETE", func(t *testing.T) {
		expected := []ExpectedScreenAudit{
			{ScreenSiteID: "DemoFlow.screen", ExpectedTextCount: 1},
		}
		report, err := runSingleScreenAuditFixtureWithExpected(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  1,
			"observed_text_count":  3,
			"elements": []any{
				map[string]any{
					"node_id":       "t-real",
					"frame_pt":      map[string]any{"x": 20, "y": 100, "width": 120, "height": 22},
					"rendered_text": "Design",
					"font_size_pt":  17,
				},
				map[string]any{
					"node_id":       "t-placeholder-1",
					"frame_pt":      map[string]any{"x": 20, "y": 140, "width": 90, "height": 20},
					"rendered_text": "SwiftUI.Text",
					"font_size_pt":  15,
				},
				map[string]any{
					"node_id":       "t-placeholder-2",
					"frame_pt":      map[string]any{"x": 20, "y": 180, "width": 90, "height": 20},
					"rendered_text": "SwiftUI.Text",
					"font_size_pt":  15,
				},
			},
		}, expected)
		if err != nil {
			t.Fatalf("expected placeholder warning only when real text meets expected count, got err: %v", err)
		}
		if report.IncompleteCount != 1 {
			t.Fatalf("IncompleteCount = %d, want 1", report.IncompleteCount)
		}
		sc := report.Screens[0]
		if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_INCOMPLETE {
			t.Fatalf("CoverageStatus = %v, want INCOMPLETE (never COMPLETE on SwiftUI.Text placeholders)", sc.CoverageStatus)
		}
		if !hasFindingCode(sc, "UNATTRIBUTED_TEXT_PLACEHOLDER", stebev1.AuditSeverity_AUDIT_SEVERITY_WARNING) {
			t.Fatalf("expected UNATTRIBUTED_TEXT_PLACEHOLDER warning, got %+v", sc.Findings)
		}
	})

	t.Run("missing compiler expected_components marks coverage INCOMPLETE", func(t *testing.T) {
		expected := []ExpectedScreenAudit{
			{
				ScreenSiteID:       "DemoFlow.screen",
				ExpectedTextCount:  1,
				ExpectedComponents: []string{"SyncUpFormSheet"},
			},
		}
		report, err := runSingleScreenAuditFixtureWithExpected(t, map[string]any{
			"screen_site_id":       "DemoFlow.screen",
			"state_id":             "defaultWorld",
			"device_profile_id":    "iphone-17-pro",
			"appearance":           "light",
			"dynamic_type_size":    "default",
			"scenario_id":          "defaultWorld",
			"logical_width_pt":     402,
			"logical_height_pt":    874,
			"text_layout_captured": true,
			"expected_text_count":  1,
			"observed_text_count":  1,
			"component_instances":  []any{},
			"elements": []any{
				map[string]any{
					"node_id":       "t-real",
					"frame_pt":      map[string]any{"x": 20, "y": 100, "width": 120, "height": 22},
					"rendered_text": "Edit Sync-Up",
					"font_size_pt":  17,
				},
			},
		}, expected)
		if err == nil {
			t.Fatalf("expected error when compiler-expected component is missing, got nil")
		}
		sc := report.Screens[0]
		if sc.CoverageStatus != stebev1.MeasurementCoverageStatus_MEASUREMENT_COVERAGE_STATUS_INCOMPLETE {
			t.Fatalf("CoverageStatus = %v, want INCOMPLETE when expected component is missing", sc.CoverageStatus)
		}
		if !hasFindingCode(sc, "MISSING_COMPONENT_ATTRIBUTION", stebev1.AuditSeverity_AUDIT_SEVERITY_ERROR) {
			t.Fatalf("expected MISSING_COMPONENT_ATTRIBUTION error, got %+v", sc.Findings)
		}
	})
}
