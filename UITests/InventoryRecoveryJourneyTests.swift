import XCTest
import UIKit

/// Dedicated controller-owned Simulator test. The runner seeds the exact bundled
/// receipt into Photos and isolates it before inventory and file operations use UI.
@MainActor
final class InventoryRecoveryJourneyTests: XCTestCase {
    private var evidence: RecoveryJourneyEvidence?
    private var bridge: RecoveryJourneyBridge?
    private var application: XCUIApplication?
    private var activeRunID = ""
    private var completed = false
    private var firstFilesTapCaptured = false
    private let keyboardIntroductionAllowance = NameEntryKeyboardReadiness.ContinueAllowance()

    private func finishEvidence() throws {
        defer { application?.terminate() }
        if let evidence, let application {
            let failures = (testRun?.failureCount ?? 1) + (testRun?.unexpectedExceptionCount ?? 0)
            if failures > 0 { evidence.recordIssue("XCTest recorded \(failures) failure(s)") }
            try evidence.finish(completed: completed && failures == 0, runID: activeRunID, app: application, test: self)
        }
    }

    func testPhotosOCRExportRestoreIntoFreshNamespace() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["RUN_INVENTORY_RECOVERY_JOURNEY"] == "1",
                          "Requires a fresh controller-owned Simulator for the exact synthetic Photos receipt.")
        // A slow hosted host drove this case to 920 seconds of its own clock.
        // Keep the case below Xcode's 1200-second maximum and the controller's
        // 1320-second command cap, with launch and finalization budgeted on top.
        executionTimeAllowance = 1140
        continueAfterFailure = false
        let journeyID = try requiredUUID("RECOVERY_JOURNEY_RUN_ID", environment)
        let sourceID = try requiredUUID("RECOVERY_SOURCE_RUN_ID", environment)
        let targetID = try requiredUUID("RECOVERY_TARGET_RUN_ID", environment)
        guard Set([journeyID, sourceID, targetID]).count == 3 else {
            throw RecoveryJourneyFailure.assertion("distinct configured UUIDs", "duplicate", "three distinct UUIDs")
        }
        let deviceID = try requiredUUID("RECOVERY_SIMULATOR_UDID", environment)
        let startupBridge = try RecoveryJourneyBridge(journeyID: journeyID, sourceID: sourceID,
                                                       targetID: targetID, deviceID: deviceID)
        let app = XCUIApplication()
        application = app
        // Cleanup also covers an installation-only launch that fails before the
        // evidence ledger or final host acknowledgement exists.
        addTeardownBlock { @MainActor [self] () async throws in try finishEvidence() }
        app.launchArguments = ["--ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        // First AUT launch may replace its preinstalled Simulator container.
        // Use only the distinct journey UUID; source/target data remain absent.
        app.launchEnvironment["UITEST_RUN_ID"] = journeyID
        app.launch()
        guard app.state == .runningForeground else {
            throw RecoveryJourneyFailure.assertion("installation launch", String(app.state.rawValue), "foreground")
        }
        app.terminate()
        guard app.state == .notRunning else {
            throw RecoveryJourneyFailure.assertion("installation termination", String(app.state.rawValue), "not running")
        }
        // The host now verifies the empty installation namespace and pins the
        // final containers once, before either scenario namespace is launched.
        try startupBridge.synchronizeInstallation(test: self)
        try startupBridge.isolatePhotosFixture(test: self)
        bridge = startupBridge
        let suffix = String(journeyID.prefix(8))
        let names = ["home_name": "Recovery Home \(suffix)", "room_name": "Recovery Room \(suffix)",
                     "item_name": "Recovery Item \(suffix)", "notes": "Recovery receipt QA"]
        let ledger = RecoveryJourneyEvidence(journeyID: journeyID, sourceID: sourceID, targetID: targetID, expected: names)
        evidence = ledger
        activeRunID = sourceID
        app.launchEnvironment["UITEST_RUN_ID"] = sourceID
        app.launch()

        try checkpoint("source_empty_free", observations: emptyAndFree(app), app: app)
        try tap(app.buttons["inventory.addFirstHome"], app: app, scroll: true)
        try enterName(names["home_name"]!, app: app)
        try openRecord(names["home_name"]!, app: app)
        try tap(app.buttons["Add a room"], app: app, scroll: true)
        try enterName(names["room_name"]!, app: app)
        try openRecord(names["room_name"]!, app: app)
        try tap(app.buttons["Add an item"], app: app, scroll: true)
        try enterName(names["item_name"]!, app: app)
        try openRecord(names["item_name"]!, app: app)
        try tap(app.buttons["item.editDetails"], app: app, scroll: true)
        let initial = ["model": "BEFORE-MODEL", "serial": "KEEP-SERIAL", "price": "USD 1.00",
                       "date": "2025-01-01", "notes": names["notes"]!]
        for field in ["model", "serial", "price", "date", "notes"] {
            try typeIntoEmptyField(app.textFields["itemEditor.\(field)"], value: initial[field]!, app: app)
        }
        try tap(app.buttons["itemEditor.save"], app: app)
        try waitForDismissal(app.buttons.matching(identifier: "itemEditor.save"))
        try checkpoint("item_before_ocr", observations: readItem(initial, app: app), app: app)
        try closeItemEditor(app)

        try tap(app.buttons["item.addAttachment"], app: app, scroll: true)
        try tap(app.buttons["import.purpose"], app: app)
        try tap(app.buttons["Receipt"], app: app)
        let purpose = app.buttons["import.purpose"]
        let selectionDeadline = ProcessInfo.processInfo.systemUptime + 10
        var observedPurpose = "<no timely string value>"
        var purposeSnapshotError: String?
        // Reuse one typed snapshot per poll for the assertion and its evidence.
        // A slow native query may outlive the wait, but cannot authorize a late
        // success. Failure reporting must not resolve the purpose control again.
        let selectedReceipt = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard ProcessInfo.processInfo.systemUptime < selectionDeadline else { return false }
            do {
                let snapshot = try purpose.snapshot()
                purposeSnapshotError = nil
                let value = snapshot.value as? String
                guard ProcessInfo.processInfo.systemUptime < selectionDeadline else { return false }
                observedPurpose = value ?? "<missing string value>"
                return observedPurpose == "Receipt"
            } catch {
                purposeSnapshotError = String(describing: error)
                return false
            }
        }, object: nil)
        let selectionSettled = XCTWaiter.wait(for: [selectedReceipt],
            timeout: max(0, selectionDeadline - ProcessInfo.processInfo.systemUptime))
        let selectionWasTimely = ProcessInfo.processInfo.systemUptime < selectionDeadline
        if selectionSettled != .completed || !selectionWasTimely || observedPurpose != "Receipt" {
            let actual = "value=\(observedPurpose); wait=\(selectionSettled); timely=\(selectionWasTimely); snapshot_error=\(purposeSnapshotError ?? "<none>")"
            try ledger.require("Receipt purpose selected", actual: actual,
                               expected: "exact Receipt value within the selection wait")
        }
        try ledger.require("Receipt purpose selected", actual: observedPurpose, expected: "Receipt")
        try tap(app.buttons["import.photos"], app: app)
        let photosAppearance = RecoveryPhotosAppearanceWindow()
        // PhotoKit verified the original and isolated this owned library before
        // scenario actions. Still reject any unexpected picker representation.
        let photoPredicate = NSPredicate(format: "label BEGINSWITH[c] %@", "Photo,")
        let photoOwners = app.scrollViews.matching(identifier: RecoveryPhotosAppearanceWindow.contentIdentifier)
        let photoObservation = try photosAppearance.waitForObservation {
            try photosAppearance.captureObservation(owners: photoOwners)
        }
        try ledger.require("seeded photo appears", photoObservation != nil)
        guard let photoObservation else { throw RecoveryPhotosAppearanceWindow.Failure.expired }
        ledger.capture("recovery-photos-picker-before-selection", app: app, test: self)
        try ledger.require("exactly one seeded photo", actual: String(photoObservation.imageCount), expected: "1")
        let photoLabel = photoObservation.label
        // Resolve the actual action afresh inside the same exact owner. Native
        // uniqueness, enabled and hittable checks still gate the single tap.
        let photos = photoOwners.element.images.matching(photoPredicate)
        ledger.capturePhotosSelection("before", fixtureIsolated: bridge != nil,
                                      app: app)
        do {
            try tap(photos.element, app: app)
        } catch {
            ledger.capturePhotosSelection("after", fixtureIsolated: bridge != nil,
                                          app: app, failure: error)
            throw error
        }
        ledger.capturePhotosSelection("after", fixtureIsolated: bridge != nil,
                                      app: app)
        // Some supported picker versions expose Add for single selection;
        // others immediately deliver the sole selected image.
        if app.buttons["Add"].exists && app.buttons["Add"].isHittable {
            try tap(app.buttons["Add"], app: app)
        }
        try ledger.require("real OCR review presented", app.navigationBars["Review recognized text"].waitForExistence(timeout: 20))
        try checkpoint("photos_receipt_selected", observations: ["purpose": observedPurpose, "photo_label": photoLabel], app: app)
        let ocr = try readOCR(selected: [], expectedPrice: nil, app: app)
        let actualPrice = ocr["price"]!
        try ledger.require("Apply disabled before explicit selection", !app.buttons["ocr.apply"].isEnabled)
        try checkpoint("ocr_review_unselected", observations: ocr, app: app)
        for key in ["model", "purchasePrice"] {
            try selectOCRField(key, app: app)
        }
        let selectedOCR = try readOCR(selected: ["model", "price"], expectedPrice: actualPrice, app: app)
        try ledger.require("Apply exactly two fields", actual: app.buttons["ocr.apply"].label, expected: "Apply 2")
        try checkpoint("ocr_selection_model_price", observations: selectedOCR, app: app)
        try tap(app.buttons["ocr.apply"], app: app)
        try waitForDismissal(app.buttons.matching(identifier: "ocr.apply"))

        let recovered = ["model": "VISTA-420", "serial": "KEEP-SERIAL", "price": actualPrice,
                         "date": "2025-01-01", "notes": names["notes"]!]
        try checkpoint("source_item_after_ocr", observations: readItem(recovered, app: app), app: app)
        try closeItemEditor(app)
        try backToDashboard(app)
        try checkpoint("source_free", observations: freeStatus(app), app: app)
        let folder = "Recovery-\(journeyID)"
        try saveExport("export.package", baseName: "source-\(journeyID)", folder: folder, createFolder: true,
                       role: .sourceZIP, checkpointName: "source_zip_saved", app: app)
        try saveExport("export.backup", baseName: "backup-\(journeyID)", folder: folder, createFolder: false,
                       role: .backup, checkpointName: "backup_saved", app: app)

        app.terminate()
        activeRunID = targetID
        app.launchEnvironment["UITEST_RUN_ID"] = targetID
        app.launch()
        try checkpoint("target_empty_free", observations: emptyAndFree(app), app: app)
        try selectExport("export.restore", app: app)
        try enterFilesFolder(folder, create: false, app: app)
        try selectRestoreBackup(folder: folder, journeyID: journeyID, app: app)
        let confirmation = app.alerts["Replace the current inventory?"]
        try ledger.require("replacement warning presented", confirmation.waitForExistence(timeout: 10))
        let warning = confirmation.staticTexts["Replace the current inventory?"].label
        try ledger.require("actual replacement warning", actual: warning, expected: "Replace the current inventory?")
        try checkpoint("restore_confirmation", observations: ["warning": warning], app: app)
        try tap(restoreConfirmationButton(in: confirmation), app: app)
        let restored = app.alerts["Inventory restored"]
        try ledger.require("restore succeeded", restored.waitForExistence(timeout: 15))
        try tap(restored.buttons["OK"], app: app)
        try openItem(names, app: app)
        try checkpoint("target_restored", observations: readItem(recovered, app: app), app: app)
        try closeItemEditor(app)

        app.terminate()
        app.launch() // Same target namespace: verifies persisted restoration.
        try openItem(names, app: app)
        try checkpoint("target_relaunched", observations: readItem(recovered, app: app), app: app)
        try closeItemEditor(app)
        let attachments = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "item.attachment."))
        try ledger.require("one restored receipt", attachments.firstMatch.waitForExistence(timeout: 10))
        try ledger.require("attachment count", actual: String(attachments.count), expected: "1")
        try tap(attachments.firstMatch, app: app, scroll: true)
        let image = app.images["attachment.originalImage"]
        try ledger.require("original decoded into preview", image.waitForExistence(timeout: 10))
        try ledger.require("preview is Receipt", actual: image.label, expected: "Receipt")
        try ledger.require("preview has visible pixels", !image.frame.intersection(app.frame).isEmpty)
        let originalName = element("attachment.originalName", app).label
        try ledger.require("original PNG filename is visible", !originalName.isEmpty && originalName.lowercased().hasSuffix(".png"))
        try checkpoint("original_preview", observations: ["original_name": originalName, "image_label": image.label], app: app)
        try tap(app.navigationBars["Receipt"].buttons["Done"], app: app)
        try backToDashboard(app)
        try saveExport("export.package", baseName: "recovered-\(journeyID)", folder: folder, createFolder: false,
                       role: .targetZIP, checkpointName: "recovered_zip_saved", app: app)
        try checkpoint("target_free", observations: freeStatus(app), app: app)
        try ledger.require("app remains foreground", app.state == .runningForeground)
        guard let bridge else {
            throw RecoveryJourneyFailure.assertion("runner bridge", "missing", "initialized")
        }
        try bridge.requireComplete()
        try checkpoint("complete", observations: ["app_state": String(app.state.rawValue)], app: app)
        completed = true
    }

    private var ledger: RecoveryJourneyEvidence { evidence! }

    private func requiredUUID(_ key: String, _ environment: [String: String]) throws -> String {
        guard let raw = environment[key], let uuid = UUID(uuidString: raw) else {
            throw RecoveryJourneyFailure.assertion(key, "missing or invalid", "explicit UUID")
        }
        return uuid.uuidString
    }

    private func element(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func checkpoint(_ name: String, observations: [String: String], app: XCUIApplication) throws {
        try ledger.checkpoint(name, runID: activeRunID, observations: observations, app: app, test: self)
    }

    private func emptyAndFree(_ app: XCUIApplication) throws -> [String: String] {
        try ledger.require("dashboard present", app.navigationBars["Room Inventory"].waitForExistence(timeout: 10))
        let empty = app.buttons["inventory.addFirstHome"]
        try reveal(empty, app: app)
        let label = empty.label
        try ledger.require("empty inventory action", actual: label, expected: "Add your first home")
        try ledger.require("empty inventory loaded", empty.isEnabled)
        var result = try freeStatus(app)
        result["empty_label"] = label
        return result
    }

    private func freeStatus(_ app: XCUIApplication) throws -> [String: String] {
        let status = app.buttons["inventory.proStatus"]
        try reveal(status, app: app)
        let label = status.label
        try ledger.require("Free UI status", actual: label, expected: "Explore Pro")
        return ["free_label": label]
    }

    private func enterName(_ value: String, app: XCUIApplication) throws {
        try AutofocusedNameEntry.type(value, in: app, allowance: keyboardIntroductionAllowance, evidence: { stage in
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "recovery-name-entry-keyboard-introduction-" + stage.rawValue
            screenshot.lifetime = .keepAlways
            self.add(screenshot)
        }, recordInitial: { before, placeholder in
            try self.ledger.require("field initially empty", before.isEmpty || before == placeholder)
        }, recordTyped: { after in
            try self.ledger.require("typed value retained", actual: after, expected: value)
        })
        try tap(app.buttons["entry.save"], app: app)
        try waitForDismissal(app.textFields.matching(identifier: "entry.name"))
    }

    private func openRecord(_ name: String, app: XCUIApplication) throws {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        try tap(row, app: app, scroll: true)
        try ledger.require("opened \(name)", app.navigationBars[name].waitForExistence(timeout: 10))
    }

    private func openItem(_ names: [String: String], app: XCUIApplication) throws {
        for key in ["home_name", "room_name", "item_name"] { try openRecord(names[key]!, app: app) }
    }

    private func typeIntoEmptyField(_ field: XCUIElement, value: String, app: XCUIApplication) throws {
        try tap(field, app: app, scroll: true)
        let before = field.value as? String ?? ""
        try ledger.require("field initially empty", before.isEmpty || before == field.placeholderValue)
        field.typeText(value)
        try ledger.require("typed value retained", actual: field.value as? String ?? "", expected: value)
    }

    private func readItem(_ expected: [String: String], app: XCUIApplication) throws -> [String: String] {
        try tap(app.buttons["item.editDetails"], app: app, scroll: true)
        var result: [String: String] = [:]
        for key in ["model", "serial", "price", "date", "notes"] {
            let field = app.textFields["itemEditor.\(key)"]
            try reveal(field, app: app)
            let value = field.value as? String ?? ""
            try ledger.require("stored raw \(key)", actual: value, expected: expected[key]!)
            result[key] = value
        }
        return result
    }

    private func closeItemEditor(_ app: XCUIApplication) throws {
        try tap(app.buttons["itemEditor.cancel"], app: app)
        try waitForDismissal(app.buttons.matching(identifier: "itemEditor.cancel"))
    }

    private func readOCR(selected: Set<String>, expectedPrice: String?, app: XCUIApplication) throws -> [String: String] {
        let fields = [("model", "model", "VISTA-420"), ("serial", "serialNumber", "QA-2026-0042"),
                      ("price", "purchasePrice", expectedPrice ?? ""), ("date", "purchaseDate", "2026-10-20")]
        var result: [String: String] = [:]
        for (key, id, expected) in fields {
            let field = app.textFields["ocr.value.\(id)"]
            try reveal(field, app: app)
            let value = field.value as? String ?? ""
            if key == "price" && expectedPrice == nil {
                try ledger.require("OCR price is the exact supported receipt amount", ["USD149.50", "USD 149.50"].contains(value))
            } else {
                try ledger.require("actual Vision \(key)", actual: value, expected: expected)
            }
            let toggle = app.switches["ocr.select.\(id)"]
            try reveal(toggle, app: app)
            let state = toggle.value as? String ?? ""
            try ledger.require("OCR selection \(key)", actual: state, expected: selected.contains(key) ? "1" : "0")
            result[key] = value
            result["selected.\(key)"] = state
        }
        return result
    }

    private func selectOCRField(_ id: String, app: XCUIApplication) throws {
        let toggles = app.switches.matching(NSPredicate(format: "identifier == %@", "ocr.select.\(id)"))
        try reveal(toggles.element, app: app)
        let window = RecoveryOCRReadinessWindow()
        typealias Node = (element: any XCUIElementSnapshot, form: (any XCUIElementSnapshot)?, inToolbar: Bool)
        typealias Observation = (snapshot: any XCUIElementSnapshot, nodes: [Node], switches: [Node], navigation: [Node])
        func observeForm() throws -> Observation {
            let snapshot = try app.snapshot()
            _ = try window.remaining(stage: .scan)
            var pending: [Node] = [(snapshot, nil, false)]
            var nodes: [Node] = []
            while let next = pending.popLast() {
                _ = try window.remaining(stage: .scan)
                guard nodes.count < 10_000 else {
                    throw RecoveryJourneyFailure.assertion("OCR geometry node bound", "exceeded", "10000 nodes")
                }
                let form = next.element.elementType == .collectionView ? next.element : next.form
                let inToolbar = next.inToolbar || next.element.elementType == .toolbar
                nodes.append((next.element, form, inToolbar))
                pending.append(contentsOf: next.element.children.reversed().map { ($0, form, inToolbar) })
            }
            let switches = nodes.filter { $0.element.elementType == .switch && $0.element.identifier == "ocr.select.\(id)" }
            let navigation = nodes.filter { $0.element.elementType == .navigationBar }.filter {
                [$0.element.identifier, $0.element.title, $0.element.label,
                 $0.element.placeholderValue ?? "", $0.element.value as? String ?? ""].contains("Review recognized text")
            }
            return (snapshot, nodes, switches, navigation)
        }
        var observation: Observation?
        var boundToggle: XCUIElement?
        var observationError: Error?
        var observedState = "<no timely observation>"
        // Retain only the unique live identity from the accepted snapshot probe.
        // Coordinates reuse that identity instead of resolving its query again.
        let readinessResult = try window.waitForProbe {
            if observation != nil || observationError != nil { return true }
            boundToggle = nil
            var candidateToggle: XCUIElement?
            do {
                observation = try window.probe(snapshotStage: .snapshot, stateStage: .state, hittabilityStage: .hittability, snapshot: observeForm, stateReady: { candidate in
                    let targets = candidate.switches
                    guard targets.count <= 1, candidate.navigation.count <= 1 else {
                        throw RecoveryJourneyFailure.assertion("OCR \(id) unique form target",
                            "switches=\(targets.count), navigation=\(candidate.navigation.count)", "one of each")
                    }
                    let target = targets.first
                    let value = target?.element.value as? String
                    let enabled = target?.element.isEnabled == true
                    observedState = "switches=\(targets.count); enabled=\(enabled); value=\(value ?? "<missing>")"
                    return target?.form != nil && candidate.navigation.count == 1 && enabled && value == "0"
                }, hittable: {
                    let matches = try window.perform(stage: .liveMatches) { toggles.allElementsBoundByAccessibilityElement }
                    guard matches.count <= 1 else {
                        throw RecoveryJourneyFailure.assertion("OCR \(id) unique live target",
                            "matches=\(matches.count)", "one exact identifier")
                    }
                    guard let toggle = matches.first else { return false }
                    let hittable = try window.perform(stage: .hittability) { toggle.isHittable }
                    observedState += "; hittable=\(hittable)"
                    if hittable { candidateToggle = toggle }
                    return hittable
                })
                if observation != nil { boundToggle = candidateToggle }
                return observation != nil
            } catch {
                // End the wait without another snapshot; retain this error in
                // the diagnostic before any observation can authorize a tap.
                observationError = error
                return true
            }
        }
        let timely = (try? window.remaining()) != nil
        if readinessResult != .completed || !timely || observation == nil || observationError != nil {
            throw RecoveryJourneyFailure.assertion("OCR \(id) readiness",
                "\(observedState); wait=\(readinessResult); timely=\(timely); observation_error=\(observationError.map { String(describing: $0) } ?? "<none>")",
                "one enabled, unselected, hittable switch within 10 seconds")
        }
        try ledger.require("OCR \(id) starts unselected and interactive", readinessResult == .completed && observation != nil)
        guard let observation, let toggle = boundToggle else {
            throw RecoveryJourneyFailure.assertion("OCR \(id) readiness observation", "missing", "completed")
        }
        // The visible label is separate from the native switch, whose frame
        // must stay narrow in this fixed English fixture. Use its verified
        // track with one left-to-right drag. Even a recorded center tap
        // has left this native switch off on the hosted runtime.
        // Never retry: a second gesture could hide an interaction failure.
        let (snapshot, nodes, switches, navigation) = observation
        try ledger.require("OCR \(id) visible form is identifiable", switches.count == 1
            && switches.first?.form != nil && navigation.count == 1)
        guard let target = switches.first, let form = target.form, let navigation = navigation.first else {
            throw RecoveryJourneyFailure.assertion("OCR form geometry", "missing", "identified")
        }
        let frame = target.element.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let dragStart = CGPoint(x: frame.minX + frame.width * 0.25, y: frame.midY)
        let dragEnd = CGPoint(x: frame.minX + frame.width * 0.75, y: frame.midY)
        let viewport = form.frame.intersection(snapshot.frame).insetBy(dx: 2, dy: 2)
        let chrome = nodes.filter {
            [.navigationBar, .tabBar, .keyboard].contains($0.element.elementType)
                || ($0.inToolbar && $0.element.elementType == .button)
        }
        let toolbars = nodes.filter { $0.element.elementType == .toolbar }
        guard chrome.count <= 64, toolbars.count <= 16 else {
            throw RecoveryJourneyFailure.assertion("OCR geometry chrome bound", "exceeded", "64 controls / 16 toolbars")
        }
        // Hittable alone proves only that some point can receive input. The
        // entire switch frame must be in this OCR form, below its navigation
        // bar, and outside keyboards, tab bars and toolbar buttons. SwiftUI can
        // expose a transparent, full-screen Toolbar container with no controls;
        // that semantic container's bounds do not describe a painted obstruction.
        let covered = chrome.contains { !$0.element.frame.isEmpty && $0.element.frame.intersects(frame) }
        let checks = ["switch_size": frame.width >= 40 && frame.width <= 80 && frame.height >= 20,
                      "inside_form": !viewport.isNull && !viewport.isEmpty && viewport.contains(frame),
                      "below_navigation": frame.minY > navigation.element.frame.maxY,
                      "outside_chrome": !covered,
                      "no_alert": !nodes.contains { $0.element.elementType == .alert }]
        func rectangle(_ frame: CGRect) -> [CGFloat] { [frame.minX, frame.minY, frame.width, frame.height] }
        let geometry: [String: Any] = ["field": id, "basis": "single_application_snapshot",
            "activation": "verified_switch_drag", "checked_region": "entire_switch_frame",
            "center": [center.x, center.y], "drag_start": [dragStart.x, dragStart.y],
            "drag_end": [dragEnd.x, dragEnd.y], "switch": rectangle(frame), "form_viewport": rectangle(viewport),
            "navigation": rectangle(navigation.element.frame), "checks": checks,
            "chrome": chrome.map { ["type": $0.element.elementType.rawValue, "frame": rectangle($0.element.frame)] },
            "toolbar_containers": toolbars.map { rectangle($0.element.frame) }]
        if let data = try? JSONSerialization.data(withJSONObject: geometry, options: [.sortedKeys]),
           data.count <= 16_384, let text = String(data: data, encoding: .utf8) {
            print("ROOM_OCR_TAP_GEOMETRY " + text)
        }
        try ledger.require("OCR \(id) entire switch is unobscured", checks.values.allSatisfy { $0 })
        let startOffset = CGVector(dx: frame.width * 0.25, dy: frame.height * 0.5)
        let endOffset = CGVector(dx: frame.width * 0.75, dy: frame.height * 0.5)
        let origin = try window.perform(stage: .coordinate) { toggle.coordinate(withNormalizedOffset: .zero) }
        let start = try window.perform(stage: .coordinate) { origin.withOffset(startOffset) }
        let end = try window.perform(stage: .coordinate) { origin.withOffset(endOffset) }
        // Read the actual shared screen origin, then the full current frame.
        // withOffset uses absolute screen-point vectors; no cache is assumed.
        let originPoint = try window.perform(stage: .origin) { origin.screenPoint }
        let liveFrame = try window.perform(stage: .currentFrame) { toggle.frame }
        guard liveFrame == frame, originPoint == liveFrame.origin else {
            throw RecoveryJourneyFailure.assertion("OCR \(id) live frame/origin", "changed", "admitted full frame and screen origin")
        }
        let startPoint = CGPoint(x: originPoint.x + startOffset.dx, y: originPoint.y + startOffset.dy)
        let endPoint = CGPoint(x: originPoint.x + endOffset.dx, y: originPoint.y + endOffset.dy)
        guard startPoint == dragStart, endPoint == dragEnd,
              frame.contains(startPoint), frame.contains(endPoint) else {
            throw RecoveryJourneyFailure.assertion("OCR \(id) activation geometry",
                "resolved start=\(startPoint), end=\(endPoint); admitted start=\(dragStart), end=\(dragEnd)",
                "unchanged drag endpoints inside the verified switch")
        }
        // Baseline pixels of the admitted switch. A native switch that received
        // an activation redraws its thumb here; an identical region after the
        // allowance is evidence that the event never reached the control.
        let admittedRegion = RecoveryOCRSwitchRegion.capture(frame: frame)
        _ = try window.remaining(stage: .gestureAdmission) // Geometry and evidence cannot authorize a late gesture.
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        // Probe immediately: XCTest's first predicate poll can spend a second
        // of this allowance before starting an already slow remote query.
        func awaitSelection(_ allowance: RecoveryOCRSelectionWindow)
            -> (RecoveryOCRSelectionWindow.Observation?, Error?, XCTWaiter.Result?) {
            var observation: RecoveryOCRSelectionWindow.Observation?
            var failure: Error?
            func observe() -> Bool {
                if observation?.selected == true || failure != nil { return true }
                do {
                    observation = try allowance.observe(identifier: "ocr.select.\(id)",
                        snapshot: { try app.snapshot() }, children: { $0.children },
                        isSwitch: { $0.elementType == .switch }, identifierOf: { $0.identifier },
                        value: { $0.value as? String }, frame: { $0.frame })
                    return observation?.selected == true
                } catch {
                    failure = error
                    return true
                }
            }
            var result: XCTWaiter.Result?
            if !observe() {
                let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    observe()
                }, object: nil)
                do {
                    result = XCTWaiter.wait(for: [selected], timeout: try allowance.remaining())
                } catch {
                    failure = error
                }
            }
            return (observation, failure, result)
        }
        func readSwitchOnce() -> (frame: CGRect?, value: String?) {
            do {
                let observation = try RecoveryOCRSelectionWindow().observe(identifier: "ocr.select.\(id)",
                    snapshot: { try app.snapshot() }, children: { $0.children },
                    isSwitch: { $0.elementType == .switch }, identifierOf: { $0.identifier },
                    value: { $0.value as? String }, frame: { $0.frame })
                return (observation.matches == 1 ? observation.frame : nil, observation.value)
            } catch {
                return (nil, nil)
            }
        }
        let selectionWindow = RecoveryOCRSelectionWindow()
        let (selectionObservation, selectionError, selectionResult) = awaitSelection(selectionWindow)
        let selectionTimely = (try? selectionWindow.remaining()) != nil
        let observed = "matches=\(selectionObservation?.matches ?? 0); value=\(selectionObservation?.value ?? "<missing>"); wait=\(selectionResult.map { String(describing: $0) } ?? "immediate"); timely=\(selectionTimely); error=\(selectionError.map { String(describing: $0) } ?? "<none>")"
        if selectionTimely, selectionError == nil, selectionObservation?.selected == true,
           selectionResult == nil || selectionResult == .completed {
            try ledger.require("OCR \(id) selected after one activation", true)
            try ledger.require("OCR \(id) selected value", actual: selectionObservation?.value ?? "", expected: "1")
            return
        }
        // One bounded second activation is permitted only when the first left no
        // trace at all: the exact switch still reads 0, its admitted frame is
        // unmoved, and its pixels are unchanged. Absent that evidence this is
        // the same failure as before the gate existed. See docs/recovery-journey.md.
        let admittedRegionAfter = RecoveryOCRSwitchRegion.capture(frame: frame)
        let regionAvailable = admittedRegion != nil && admittedRegionAfter != nil
        let retryAdmission = RecoveryOCRSelectionWindow.retryAdmission(
            observation: selectionObservation, admittedFrame: frame,
            regionAvailable: regionAvailable,
            regionUnchanged: regionAvailable && admittedRegion!.isIdentical(to: admittedRegionAfter!))
        var retryRecord: [String: Any] = ["schema_version": 1, "field": id, "activations": 1,
                                          "observed": observed, "retry": retryAdmission.description]
        guard retryAdmission == .allowed else {
            if let data = try? JSONSerialization.data(withJSONObject: retryRecord, options: [.sortedKeys]),
               data.count <= 4_096, let text = String(data: data, encoding: .utf8) {
                print("ROOM_OCR_ACTIVATION_RETRY_V1 " + text)
            }
            throw RecoveryJourneyFailure.assertion("OCR \(id) selected after one activation",
                observed + "; retry=\(retryAdmission)", "one selected target switch observed within 10 seconds")
        }
        // Canary: the retry is authorised only after a reversible gesture proves
        // the input channel is delivering events *now*. A canary that does not
        // move the admitted frame cancels the retry; it can never authorise one.
        let canaryStart = try RecoveryOCRReadinessWindow().perform(stage: .coordinate) {
            origin.withOffset(CGVector(dx: 0, dy: -60))
        }
        let canaryEnd = try RecoveryOCRReadinessWindow().perform(stage: .coordinate) {
            origin.withOffset(CGVector(dx: 0, dy: -140))
        }
        canaryStart.press(forDuration: 0.05, thenDragTo: canaryEnd, withVelocity: .slow, thenHoldForDuration: 0.05)
        let moved = readSwitchOnce()
        let movedBy = moved.frame.map { abs($0.minY - frame.minY) }
        canaryEnd.press(forDuration: 0.05, thenDragTo: canaryStart, withVelocity: .slow, thenHoldForDuration: 0.05)
        let restored = readSwitchOnce()
        func box(_ rect: CGRect) -> [CGFloat] { [rect.minX, rect.minY, rect.width, rect.height] }
        var canaryRecord: [String: Any] = [:]
        canaryRecord["moved_by"] = movedBy.map { Double($0) } ?? NSNull()
        canaryRecord["restored"] = restored.frame.map(box) ?? NSNull()
        canaryRecord["value"] = restored.value ?? NSNull()
        retryRecord["canary"] = canaryRecord
        func record(_ outcome: String) -> String {
            retryRecord["result"] = outcome
            guard let data = try? JSONSerialization.data(withJSONObject: retryRecord, options: [.sortedKeys]),
                  data.count <= 4_096, let text = String(data: data, encoding: .utf8) else { return "" }
            print("ROOM_OCR_ACTIVATION_RETRY_V1 " + text)
            return text
        }
        guard let movedByValue = movedBy, movedByValue >= 20 else {
            let detail = "canary_moved_by=\(movedBy.map { String(describing: $0) } ?? "<unreadable>")"
            _ = record("cancelled")
            throw RecoveryJourneyFailure.assertion("OCR \(id) input channel not delivering",
                detail, "a reversible canary that moves the admitted switch frame before a retry")
        }
        guard restored.frame == frame, restored.value == "0" else {
            let detail = "canary_moved_by=\(movedByValue); restored=\(restored.frame.map { box($0) }.map { String(describing: $0) } ?? "<unreadable>"); value=\(restored.value ?? "<unreadable>")"
            _ = record("cancelled")
            throw RecoveryJourneyFailure.assertion("OCR \(id) input canary not reversible",
                detail, "the admitted switch frame restored before a retry")
        }
        // Second and final activation at the same admitted screen points.
        let admission = RecoveryOCRReadinessWindow()
        let retryOrigin = try admission.perform(stage: .origin) { origin.screenPoint }
        let retryFrame = try admission.perform(stage: .currentFrame) { toggle.frame }
        let retryStart = try admission.perform(stage: .coordinate) { start.screenPoint }
        let retryEnd = try admission.perform(stage: .coordinate) { end.screenPoint }
        guard retryFrame == frame, retryOrigin == frame.origin,
              retryStart == startPoint, retryEnd == endPoint else {
            _ = record("cancelled")
            throw RecoveryJourneyFailure.assertion("OCR \(id) retry activation geometry",
                "frame=\(box(retryFrame)); start=\(retryStart); end=\(retryEnd)",
                "the admitted frame and endpoints unchanged by the canary")
        }
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        let retryWindow = RecoveryOCRSelectionWindow()
        let (retryObservation, retryError, retryResult) = awaitSelection(retryWindow)
        let retryTimely = (try? retryWindow.remaining()) != nil
        guard retryTimely, retryError == nil, retryObservation?.selected == true,
              retryResult == nil || retryResult == .completed else {
            _ = record("dropped")
            throw RecoveryJourneyFailure.assertion("OCR \(id) selected after two activations",
                "activations=2; canary=delivered; matches=\(retryObservation?.matches ?? 0); value=\(retryObservation?.value ?? "<missing>"); timely=\(retryTimely)",
                "one selected target switch after the single permitted retry")
        }
        _ = record("selected")
        try ledger.require("OCR \(id) first activation left no trace", true)
        try ledger.require("OCR \(id) input canary moved and restored the admitted switch", true)
        try ledger.require("OCR \(id) selected after two activations", true)
        try ledger.require("OCR \(id) selected value", actual: retryObservation?.value ?? "", expected: "1")
    }

    private func backToDashboard(_ app: XCUIApplication) throws {
        for _ in 0..<3 {
            if app.navigationBars["Room Inventory"].exists { return }
            try tap(app.navigationBars.buttons.element(boundBy: 0), app: app)
        }
        try ledger.require("returned to dashboard", app.navigationBars["Room Inventory"].waitForExistence(timeout: 5))
    }

    private func selectExport(_ id: String, app: XCUIApplication) throws {
        // Native Menu rows can omit SwiftUI accessibility identifiers. This
        // English-only journey selects one exact, visible action title instead.
        let titles = ["export.package": "Inventory package · ZIP",
                      "export.backup": "Restorable backup + originals",
                      "export.restore": "Restore a backup"]
        guard let title = titles[id] else {
            throw RecoveryJourneyFailure.assertion("known export action", id, "package, backup or restore")
        }
        try tap(app.buttons["inventory.exportMenu"], app: app)
        let actions = app.buttons.matching(NSPredicate(format: "label == %@", title))
        for _ in 0..<5 {
            let count = actions.count
            try ledger.require("export action is unambiguous: \(id)", count <= 1)
            if count == 1 {
                let action = actions.element(boundBy: 0)
                if action.isHittable { try tap(action, app: app); return }
            }
            let anchors = ["Restore a backup", "Restorable backup + originals", "Item table · CSV", "Report · PDF", "Inventory package · ZIP"]
            guard let anchor = anchors.map({ app.buttons[$0] }).first(where: { $0.exists && $0.isHittable }) else { break }
            let point = anchor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -110)))
        }
        try ledger.require("export action reachable: \(id)", false)
    }

    private func saveExport(_ action: String, baseName: String, folder: String, createFolder: Bool,
                            role: RecoveryJourneyBridge.Role, checkpointName: String, app: XCUIApplication) throws {
        guard let bridge else {
            throw RecoveryJourneyFailure.assertion("runner bridge", "missing", "initialized")
        }
        try bridge.synchronize(role: role, phase: .before, test: self)
        try selectExport(action, app: app)
        // The share action is a cell whose child text repeats its label. Match
        // the typed action, not every element in the remote share hierarchy.
        let saveToFiles = app.cells.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "actionGroupCell", "Save to Files"))
        let shareAction = FilesNavigationReadiness.sharePresentation()
        // Resolve the exact action once per probe and retain its accessibility
        // identity through the live gates and one tap, inside the same window.
        try shareAction.waitAndTapBoundElement(
            matchingElements: { saveToFiles.allElementsBoundByAccessibilityElement },
            enabled: { $0.isEnabled }, hittable: { $0.isHittable }, tap: { $0.tap() })
        // Let the existing Files presentation window observe a positive
        // navigation state before querying the save action. The remote picker
        // can appear after a short, label-only existence wait has already ended.
        try enterFilesFolder(folder, create: createFolder, app: app)
        let pickers = app.otherElements.matching(NSPredicate(format: "identifier == %@", FilesNavigationReadiness.pickerIdentifier))
        func saveButton(_ observation: FilesNavigationReadiness.SelectionObservation,
                        window: FilesNavigationReadiness) throws -> XCUIElement {
            // Bind every native action to the exact owner seen in this probe.
            // Its descriptive title need not equal the current folder title.
            try window.perform {
                pickers.otherElements.matching(identifier: observation.ownerIdentifier)
                    .navigationBars.matching(identifier: FilesNavigationReadiness.navigationBarIdentifier)
                    .buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@",
                                                   "DOCPicker.actionButton", "Save")).element
            }
        }
        let dialog = FilesNavigationReadiness(timeout: FilesNavigationReadiness.systemProviderAllowance)
        let saveReady = try dialog.waitForSelection(
            observe: { try dialog.captureSelection(folder: folder, pickers: pickers) },
            enabled: { try saveButton($0, window: dialog).isEnabled },
            hittable: { try self.admitSaveAction(saveButton($0, window: dialog), window: dialog) })
        try ledger.require("Files save dialog presented", saveReady)
        let filename = pickers.textFields.matching(identifier: "DOCPicker.filenameTextField").element
        try tap(filename, app: app)
        let existingName = filename.value as? String ?? ""
        try ledger.require("export filename editable", !existingName.isEmpty)
        filename.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        filename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingName.count) + baseName)
        let observedName: String
        do {
            // One observation allowance after the single input. A partial echo
            // never triggers another interaction or renews this deadline.
            let began = ProcessInfo.processInfo.systemUptime
            let echo = FilesNavigationReadiness(timeout: FilesNavigationReadiness.systemProviderAllowance)
            var lastReturned: String?
            var readsStarted = 0
            var readsReturned = 0
            var stage = "waiting"
            var matched = false
            defer {
                let record: [String: Any] = [
                    "schema_version": 1, "phase": "export_filename_echo", "role": role.rawValue,
                    "expected": baseName, "last_returned": lastReturned.map { $0 as Any } ?? NSNull(),
                    "reads_started": readsStarted, "reads_returned": readsReturned,
                    "stage": stage, "allowance_seconds": FilesNavigationReadiness.systemProviderAllowance,
                    "elapsed_seconds": ProcessInfo.processInfo.systemUptime - began,
                    "result": matched ? "matched" : "failed"
                ]
                if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
                   data.count <= 4_096, let text = String(data: data, encoding: .utf8) {
                    print("ROOM_FILES_FILENAME_ECHO_V1 \(text)")
                }
            }
            observedName = try echo.waitForFilenameEcho(expected: baseName, readValue: {
                stage = "reading_value"
                readsStarted += 1
                // Resolve the unique typed field on every fresh value read.
                let value = pickers.textFields.matching(identifier: "DOCPicker.filenameTextField").element.value as? String
                lastReturned = value
                readsReturned += 1
                stage = "value_returned"
                return value
            })
            matched = true
            stage = "completed"
        }
        try ledger.require("unique export base name", actual: observedName, expected: baseName)
        let observedTitle = filesFolderTitles(folder, app: app).element(boundBy: 0).label
        let actionsSuffix = ", Actions Menu"
        let observedFolder = observedTitle.hasSuffix(actionsSuffix)
            ? String(observedTitle.dropLast(actionsSuffix.count)) : observedTitle
        try ledger.require("unique export folder", actual: observedFolder, expected: folder)
        ledger.capture("recovery-\(checkpointName)-save-dialog", app: app, test: self)
        guard let homeName = ledger.expected["home_name"] else {
            throw RecoveryJourneyFailure.assertion("export return home", "missing", "run-bound home")
        }
        // Editing and capture can change the remote hierarchy. Resolve and
        // admit the exact Save action again, then tap once in that same window.
        let saving = FilesNavigationReadiness(timeout: FilesNavigationReadiness.systemProviderAllowance)
        try saving.waitAndTapSelection(
            observe: { try saving.captureSelection(folder: folder, pickers: pickers) },
            enabled: { try saveButton($0, window: saving).isEnabled },
            hittable: { try self.admitSaveAction(saveButton($0, window: saving), window: saving) },
            tap: { try self.tapSaveAction(saveButton($0, window: saving), window: saving) })
        let returning = ExportReturnReadiness(homeName: homeName)
        var returnSucceeded = false
        do {
            defer {
                var record = returning.diagnostic
                record["role"] = role.rawValue
                record["result"] = returnSucceeded ? "returned" : "failed"
                if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
                   data.count <= 16_384, let text = String(data: data, encoding: .utf8) {
                    print("ROOM_EXPORT_RETURN_V3 " + text)
                }
            }
            // Each probe takes one immutable app snapshot. Remote Files nodes may
            // be omitted, so their absence is never our return condition. Unique
            // positive anchors identify the screen; the run-bound home also
            // needs current native hittability, resolved uniquely by the stable
            // ID selected in that snapshot, without a second label search;
            // these observations are sequential, not an atomic hierarchy snapshot.
            let close = app.navigationBars.matching(identifier: "UIActivityContentView").buttons
                .matching(NSPredicate(format: "identifier == %@ AND label == %@", "header.closeButton", "Close"))
                .firstMatch
            returnSucceeded = try returning.waitForReturn(observe: {
                let root = try app.snapshot()
                var nodes: [ExportReturnReadiness.Element] = []
                var pending = root.children.reversed().map { ($0, Optional<Int>.none) }
                while let (node, parent) = pending.popLast() {
                    guard nodes.count < 10_000 else { throw ExportReturnReadiness.Failure.invalidObservation }
                    let kind: ExportReturnReadiness.Kind
                    switch node.elementType {
                    case .button: kind = .button
                    case .staticText: kind = .text
                    case .navigationBar: kind = .navigationBar
                    case .alert: kind = .alert
                    default: kind = .other
                    }
                    let index = nodes.count
                    nodes.append(.init(kind: kind, identifier: node.identifier, label: node.label,
                                       enabled: node.isEnabled, frame: node.frame, parent: parent))
                    pending.append(contentsOf: node.children.reversed().map { ($0, Optional(index)) })
                }
                return .init(frame: root.frame, elements: nodes)
            }, isHittable: { target in
                switch target {
                case let .home(identifier):
                    return app.buttons.matching(NSPredicate(format: "identifier == %@", identifier)).element.isHittable
                case .shareClose: return close.isHittable
                }
            }, close: { close.tap() })
        }
        try ledger.require("sheet dismissed", returnSucceeded)
        try ledger.require("export returned to dashboard", returnSucceeded)
        try bridge.synchronize(role: role, phase: .after, test: self)
        try checkpoint(checkpointName, observations: ["save_name": observedName, "folder": observedFolder], app: app)
    }

    /// A remote Files action cannot be admitted through XCTest hit testing: the
    /// picker lives in another process, and `isHittable` raises an XCTIssue —
    /// "Activation point invalid and no suggested hit points based on element
    /// frame" — once its view hands off, which aborts the journey instead of
    /// answering false. Admit the exact bound button by a freshly re-read frame
    /// that can carry a tap. Identity, enabled state and the frame are all
    /// still required; a stale frame now fails the later filename, dismissal
    /// and return assertions rather than killing the run mid-dialog.
    private func admitSaveAction(_ button: XCUIElement, window: FilesNavigationReadiness) throws -> Bool {
        let frame = try window.perform { button.frame }
        let admitted = frame.width >= 1 && frame.height >= 1
            && frame.minX.isFinite && frame.minY.isFinite
            && frame.maxX.isFinite && frame.maxY.isFinite
            && frame.maxX > 0 && frame.maxY > 0
        guard !admitted else { return true }
        let record: [String: Any] = ["schema_version": 1, "action": "save",
                                     "frame": [frame.minX, frame.minY, frame.width, frame.height],
                                     "admitted": false]
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
           data.count <= 512, let text = String(data: data, encoding: .utf8) {
            print("ROOM_FILES_SAVE_ADMISSION_V1 " + text)
        }
        return false
    }

    private func tapSaveAction(_ button: XCUIElement, window: FilesNavigationReadiness) throws {
        try window.perform { button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func enterFilesFolder(_ folder: String, create: Bool, app: XCUIApplication) throws {
        let localTitle = UIDevice.current.userInterfaceIdiom == .pad ? "On My iPad" : "On My iPhone"
        // A cold document service can still be starting after the presentation
        // tap returns. An empty sheet is not evidence that Back is the next step.
        var state = try waitForFilesNavigationState(folder, localTitle: localTitle,
                                                    app: app, initial: true)
        var navigationActions = 0
        navigation: while true {
            switch state {
            case .targetFolder:
                try ledger.require("existing target folder expected", !create)
                return
            case .localRoot:
                break navigation
            case .localEntry, .browse, .back:
                guard navigationActions < 5 else {
                    throw RecoveryJourneyFailure.assertion("bounded Files navigation", "exhausted", "local location within five actions")
                }
            }
            switch state {
            case .localEntry:
                let local = fileItem(localTitle, app: app)
                if !firstFilesTapCaptured {
                    firstFilesTapCaptured = true
                    ledger.captureFirstFilesTap("before", localTitle: localTitle, app: app)
                    // Keep the diagnostic pair when tap readiness throws; the
                    // nonthrowing capture preserves the original failure.
                    defer {
                        ledger.captureFirstFilesTap("after", localTitle: localTitle, app: app)
                    }
                    try tap(local, app: app)
                } else {
                    try tap(local, app: app)
                }
            case .browse:
                // The sheet can settle from its sidebar root into a location
                // between the observation that classified this state and this
                // action. Acting on that stale classification found no Browse
                // control and recorded a missing match, which with
                // continueAfterFailure = false ended the journey instead of
                // reaching the reclassification below. Only a Browse control
                // counted by this fresh query authorizes the action.
                let browse = app.buttons.matching(NSPredicate(
                    format: "identifier == %@ OR label == %@", "Browse", "Browse"))
                guard browse.count == 1 else {
                    navigationActions += 1
                    state = try waitForFilesNavigationState(folder, localTitle: localTitle,
                                                            app: app, initial: false)
                    continue
                }
                try tap(browse.element(boundBy: 0), app: app)
            case .back:
                try tap(filesBackButton(app: app), app: app)
            case .targetFolder, .localRoot:
                throw RecoveryJourneyFailure.assertion("Files navigation action", "folder state", "navigation control")
            }
            navigationActions += 1
            state = try waitForFilesNavigationState(folder, localTitle: localTitle,
                                                   app: app, initial: false)
        }
        try ledger.require("local Files location selected", filesFolderIsOpen(localTitle, app: app))
        var createdFolderObserved = false
        if create {
            try ledger.require("run folder does not already exist", !fileItem(folder, app: app).exists)
            let more = app.buttons.matching(NSPredicate(format: "label == 'More' OR label == 'More Actions'")).firstMatch
            try tap(more, app: app)
            try tap(app.buttons["New Folder"], app: app)
            let inlineFields = app.textViews.matching(identifier: "DOC.inlineRenameField")
            let inline = inlineFields.element(boundBy: 0)
            if inline.waitForExistence(timeout: 5) {
                try ledger.require("unique inline folder editor", inlineFields.count == 1)
                try ledger.require("inline folder editor ready", inline.isHittable && inline.isEnabled)
                let previous = inline.value as? String ?? ""
                try ledger.require("inline default folder name present", !previous.isEmpty && previous.count <= 255)
                // New Folder focuses and selects its inline name. Type directly
                // so another tap cannot collapse the selection into the name.
                inline.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + folder)
                try ledger.require("folder name entered", actual: inline.value as? String ?? "", expected: folder)
                let done = app.keyboards.buttons.matching(identifier: "Done")
                try ledger.require("unique folder keyboard Done", done.count == 1)
                try tap(done.element(boundBy: 0), app: app)
                let creation = FilesNavigationReadiness(timeout: FilesNavigationReadiness.systemProviderAllowance)
                let began = ProcessInfo.processInfo.systemUptime
                var folderReady = false
                var titleCount: Int?
                do {
                    defer {
                        let record: [String: Any] = [
                            "schema_version": 1, "phase": "inline_creation", "folder": folder,
                            "allowance_seconds": FilesNavigationReadiness.systemProviderAllowance,
                            "elapsed_seconds": ProcessInfo.processInfo.systemUptime - began,
                            "result": folderReady ? "ready" : "failed",
                            "last_stage": creation.titleCaptureStage.rawValue,
                            "last_returned_title_count": titleCount as Any? ?? NSNull()
                        ]
                        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
                           data.count <= 4_096, let text = String(data: data, encoding: .utf8) {
                            print("ROOM_FILES_CREATION_V1 \(text)")
                        }
                    }
                    let navigationBars = app.navigationBars.matching(identifier:
                        FilesNavigationReadiness.navigationBarIdentifier)
                    folderReady = try creation.waitForCreatedFolderObservation(
                        titleCount: {
                            let count = try creation.captureTargetFolderTitleCount(title: folder,
                                navigationBars: navigationBars)
                            titleCount = count
                            return count
                        })
                }
                try ledger.require("newly created run folder ready", folderReady)
                createdFolderObserved = folderReady
            } else {
                let field = app.alerts.textFields.firstMatch
                try ledger.require("folder alert field appeared", field.waitForExistence(timeout: 10))
                try ledger.require("unique folder alert field", app.alerts.textFields.count == 1)
                try tap(field, app: app)
                let previous = field.value as? String ?? ""
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + folder)
                try ledger.require("folder name entered", actual: field.value as? String ?? "", expected: folder)
                let createButton = app.alerts.buttons.matching(NSPredicate(format: "label == 'Done' OR label == 'Create'")).firstMatch
                try tap(createButton, app: app)
            }
        }
        if createdFolderObserved {
            // The timely, unique exact title already proves both assertions.
            // Requerying its live properties could trigger another remote wait
            // or an unnecessary row tap in the folder that is already open.
            try ledger.require("run folder title appeared", createdFolderObserved)
            try ledger.require("run folder opened", createdFolderObserved)
            return
        }
        if try !filesFolderIsOpen(folder, app: app) { try tap(fileItem(folder, app: app), app: app, scroll: true) }
        try ledger.require("run folder title appeared", filesFolderTitles(folder, app: app).element(boundBy: 0).waitForExistence(timeout: 5))
        try ledger.require("run folder opened", filesFolderIsOpen(folder, app: app))
    }

    private func filesBackButton(app: XCUIApplication) -> XCUIElement {
        app.navigationBars.buttons.matching(NSPredicate(
            format: "label == 'Back' OR label == 'Locations' OR label == 'Browse'")).firstMatch
    }

    private func waitForFilesNavigationState(_ folder: String, localTitle: String,
                                            app: XCUIApplication, initial: Bool) throws -> FilesNavigationReadiness.State {
        let allowance = FilesNavigationReadiness.systemProviderAllowance
        let readiness = FilesNavigationReadiness(timeout: allowance)
        let began = ProcessInfo.processInfo.systemUptime
        var selected: FilesNavigationReadiness.State?
        defer {
            let capture = readiness.navigationCaptureDiagnostics
            let record: [String: Any] = [
                "schema_version": 2, "phase": initial ? "presentation" : "navigation",
                "allowance_seconds": allowance,
                "elapsed_seconds": ProcessInfo.processInfo.systemUptime - began,
                "result": selected == nil ? "failed" : "ready",
                "state": selected.map { String(describing: $0) } as Any? ?? NSNull(),
                "query_attempts": capture.queryAttempts, "queries_completed": capture.queriesCompleted,
                "snapshot_attempts": capture.snapshotAttempts, "snapshots_completed": capture.snapshotsCompleted,
                "last_query_seconds": capture.lastQueryDuration as Any? ?? NSNull(),
                "last_query_remaining_seconds": capture.lastQueryRemainingAtStart as Any? ?? NSNull(),
                "last_snapshot_seconds": capture.lastSnapshotDuration as Any? ?? NSNull(),
                "last_snapshot_remaining_seconds": capture.lastSnapshotRemainingAtStart as Any? ?? NSNull(),
                "last_picker_count": capture.lastPickerCount as Any? ?? NSNull(),
                "last_node_count": capture.lastNodeCount, "last_stage": capture.stage
            ]
            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
               data.count <= 4_096, let text = String(data: data, encoding: .utf8) {
                print("ROOM_FILES_NAVIGATION_V1 \(text)")
            }
        }
        let state = try readiness.waitForState {
            // Resolve exact remote picker matches once, then classify a snapshot
            // of the sole accessibility-bound result without an indexed re-query.
            try readiness.captureNavigationState(folder: folder, localTitle: localTitle, app: app)
        }
        selected = state
        return state
    }

    private func filesFolderTitles(_ title: String, app: XCUIApplication) -> XCUIElementQuery {
        // Local storage uses a static title; a folder title can be a menu button.
        // Direct children avoid counting a button's own title a second time.
        app.navigationBars.children(matching: .any).matching(NSPredicate(
            format: "(elementType == %d AND label == %@) OR (elementType == %d AND label == %@)",
            XCUIElement.ElementType.staticText.rawValue, title,
            XCUIElement.ElementType.button.rawValue, title + ", Actions Menu"))
    }

    private func filesFolderIsOpen(_ title: String, app: XCUIApplication) throws -> Bool {
        let titles = filesFolderTitles(title, app: app)
        let count = titles.count
        guard count <= 1 else {
            throw RecoveryJourneyFailure.assertion("unique Files folder title", String(count), "at most one: \(title)")
        }
        return count == 1 && titles.element(boundBy: 0).isHittable
    }

    private func fileItem(_ name: String, app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", name, name + ".", name + ",")
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    private func selectRestoreBackup(folder: String, journeyID: String, app: XCUIApplication) throws {
        let filename = "backup-\(journeyID).roominventory"
        let began = ProcessInfo.processInfo.systemUptime
        let selection = FilesNavigationReadiness(timeout: FilesNavigationReadiness.systemProviderAllowance)
        var tapped = false
        var tapAdmissions = 0
        var lastCounts: [String: Int] = [:]
        var stage = "starting"
        defer {
            let record: [String: Any] = [
                "schema_version": 2, "phase": "restore_backup", "journey_id": journeyID,
                "folder": folder, "filename": filename, "allowance_seconds": FilesNavigationReadiness.systemProviderAllowance,
                "elapsed_seconds": ProcessInfo.processInfo.systemUptime - began,
                "result": tapped ? "tapped" : "failed", "tap_admissions": tapAdmissions,
                "last_returned_counts": lastCounts, "stage": stage
            ]
            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
               data.count <= 4_096, let text = String(data: data, encoding: .utf8) {
                print("ROOM_FILES_SELECTION_V2 \(text)")
            }
        }
        let pickers = app.otherElements.matching(NSPredicate(format: "identifier == %@", FilesNavigationReadiness.pickerIdentifier))
        // The identifier has a stable type suffix; the label also contains
        // presentation-dependent time and size. Every live lookup stays scoped
        // to the owner observed with the exact current folder and filename.
        // Snapshot classification and native readiness remain sequential.
        func target(_ observation: FilesNavigationReadiness.SelectionObservation) throws -> XCUIElement {
            try selection.perform {
                pickers.otherElements.matching(identifier: observation.ownerIdentifier)
                    .collectionViews.matching(identifier: "File View")
                    .cells.matching(identifier: filename + ", roominventory").element
            }
        }
        try selection.waitAndTapSelection(
            observe: {
                stage = "snapshot"
                lastCounts = [:]
                let observed = try selection.captureSelection(folder: folder, target: .backup(filename: filename),
                                                               pickers: pickers)
                lastCounts["complete_snapshot_scope"] = observed == nil ? 0 : 1
                return observed
            },
            enabled: { stage = "enabled"; return try target($0).isEnabled },
            hittable: { stage = "hittable"; return try target($0).isHittable },
            tap: { stage = "tap"; tapAdmissions += 1; try target($0).tap() })
        tapped = true
        stage = "completed"
    }

    private func restoreConfirmationButton(in alert: XCUIElement) throws -> XCUIElement {
        let matches = alert.buttons.matching(identifier: "restore.confirm")
        try ledger.require("Restore button appeared", matches.firstMatch.waitForExistence(timeout: 10))
        let count = matches.count
        try ledger.require("bounded Restore button representation", (1...2).contains(count))
        let outer = matches.element(boundBy: 0)
        try ledger.require("Restore button label", actual: outer.label, expected: "Restore backup")
        let nested = outer.buttons.matching(identifier: "restore.confirm")
        try ledger.require("Restore duplicate is nested", nested.count == count - 1)
        let target = count == 2 ? nested.element(boundBy: 0) : outer
        try ledger.require("Restore target label", actual: target.label, expected: "Restore backup")
        let outerFrame = outer.frame
        try ledger.require("Restore button has visible bounds", !outerFrame.isEmpty)
        try ledger.require("Restore target shares wrapper bounds", target.frame == outerFrame)
        // Some runtimes expose an inaccessible wrapper with the same identifier.
        // The real leaf still passes the normal enabled/hittable wait before tap.
        return target
    }

    private func tap(_ target: XCUIElement, app: XCUIApplication, scroll: Bool = false) throws {
        if scroll { try reveal(target, app: app) }
        // Presence is re-read before every attribute read. A predicate
        // expectation over a control that the sheet replaced reported a missing
        // match as a test issue, which continueAfterFailure = false turns into
        // the end of the journey instead of a bounded, reported failure.
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while true {
            if !target.exists {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                if remaining <= 0 || !target.waitForExistence(timeout: remaining) {
                    try ledger.require("control exists", false)
                }
                continue
            }
            if target.isHittable && target.isEnabled { target.tap(); return }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { break }
            RunLoop.current.run(until: Date().addingTimeInterval(min(0.1, remaining)))
        }
        try ledger.require("control interactive", false)
    }

    private func waitForDismissal(_ query: XCUIElementQuery) throws {
        let dismissal = ElementDismissalReadiness(timeout: 30)
        var outcome = "threw"
        defer {
            let diagnostic = dismissal.queryDiagnostics
            let record: [String: Any] = [
                "schema_version": 1, "allowance_seconds": dismissal.allowance,
                "query_attempts": diagnostic.attempts,
                "last_query_returned_count": diagnostic.returnedCount as Any? ?? NSNull(),
                "last_query_duration_seconds": diagnostic.duration as Any? ?? NSNull(),
                "last_query_threw": diagnostic.threw,
                "last_admitted_count": dismissal.lastCount as Any? ?? NSNull(),
                "outcome": outcome
            ]
            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
               let text = String(data: data, encoding: .utf8) {
                print("ROOM_DISMISSAL_V1 " + text)
            }
        }
        let dismissed = try dismissal.waitForDismissal { query.count }
        outcome = dismissed ? "dismissed" : "not_dismissed"
        try ledger.require("sheet dismissed", dismissed)
    }

    private func reveal(_ target: XCUIElement, app: XCUIApplication) throws {
        if target.exists && target.isHittable { return }
        // Bound both directions; Forms and lazy Lists may reset on sheet entry.
        for down in [false, true, false] {
            for _ in 0..<5 {
                if target.exists && target.isHittable { return }
                let content = app.collectionViews.allElementsBoundByIndex.last ?? app.scrollViews.allElementsBoundByIndex.last ?? app
                let frame = content.frame.intersection(app.frame)
                let bottom = min(frame.maxY - 30, app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 65 : frame.maxY - 30)
                let top = frame.minY + 90
                try ledger.require("visible scroll area", bottom > top)
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let high = origin.withOffset(CGVector(dx: frame.midX, dy: top + (bottom - top) * 0.2))
                let low = origin.withOffset(CGVector(dx: frame.midX, dy: top + (bottom - top) * 0.8))
                if down { high.press(forDuration: 0.05, thenDragTo: low) }
                else { low.press(forDuration: 0.05, thenDragTo: high) }
            }
        }
        try ledger.require("control reachable by bounded scrolling", target.exists && target.isHittable)
    }
}
