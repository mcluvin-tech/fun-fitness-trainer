import XCTest

final class FunFitnessTrainerUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchSeeded() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded"]
        app.launch()
        return app
    }

    private func launchOnboarding() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingOnboarding"]
        app.launch()
        return app
    }

    // 1. Full 6-step Onboarding journey
    func test01_FullOnboardingFlow() throws {
        let app = launchOnboarding()
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 8))

        for _ in 0..<8 {
            if app.buttons["Today"].exists && app.buttons["Progress"].exists {
                break
            }
            let nextCandidates = ["Get Started", "Continue", "Next", "Skip for now", "Start training", "Finish", "Done"]
            var tapped = false
            for label in nextCandidates {
                let btn = app.buttons[label]
                if btn.exists && btn.isHittable {
                    btn.tap()
                    tapped = true
                    break
                }
            }
            if !tapped {
                let buttons = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.label != "Back" }
                if let last = buttons.last {
                    last.tap()
                }
            }
            usleep(400_000)
        }

        let arrived = app.buttons["Today"].waitForExistence(timeout: 6)
            || app.buttons["Talk to Larry"].waitForExistence(timeout: 6)
        XCTAssertTrue(arrived, "Expected to finish onboarding and land on Today or Larry")
    }

    // 2. Three-tab pill navigation & pill hiding on Larry
    func test02_ThreeTabPillNavigation() throws {
        let app = launchSeeded()
        let todayTab = app.buttons["Today"]
        let larryTab = app.buttons["Larry"]
        let progressTab = app.buttons["Progress"]

        XCTAssertTrue(todayTab.waitForExistence(timeout: 8), "Today tab should exist")
        XCTAssertTrue(larryTab.exists, "Larry tab should exist")
        XCTAssertTrue(progressTab.exists, "Progress tab should exist")

        progressTab.tap()
        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 5), "Progress navigation bar should appear")
        XCTAssertTrue(todayTab.exists, "Tab pill should remain visible on Progress")

        todayTab.tap()
        XCTAssertTrue(app.staticTexts["2 Eggs"].waitForExistence(timeout: 5), "Seeded meal should appear on Today")

        larryTab.tap()
        XCTAssertTrue(app.buttons["Talk to Larry"].waitForExistence(timeout: 5), "Larry mic button should appear")
        XCTAssertTrue(app.buttons["Photograph food"].exists, "Camera button should exist on Larry")
        XCTAssertTrue(app.buttons["Type a message"].exists, "Keyboard toggle should exist on Larry")
        XCTAssertFalse(progressTab.isHittable, "Three-tab pill must be hidden on Larry screen")

        let backBtn = app.buttons["Back to Today"].exists ? app.buttons["Back to Today"] : app.buttons["Today"]
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            XCTAssertTrue(progressTab.waitForExistence(timeout: 5), "Tab pill should reappear on Today")
        }
    }

    // 3. Today dashboard: Quick Add, Meal Edit (servings), and Delete
    func test03_TodayQuickAddAndMealEditDelete() throws {
        let app = launchSeeded()
        XCTAssertTrue(app.staticTexts["2 Eggs"].waitForExistence(timeout: 8))

        app.swipeUp()
        // Larry's hidden Log again cards carry the same "Quick add" labels, so skip those.
        let quickAddChip = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != %@", "Greek Yogurt Bowl", "larryLogAgainAdd")).firstMatch
        XCTAssertTrue(quickAddChip.waitForExistence(timeout: 5), "Yesterday's Greek Yogurt Bowl should appear in QUICK ADD")
        quickAddChip.tap()
        usleep(500_000)

        app.swipeDown()
        let eggsRow = app.staticTexts["2 Eggs"].firstMatch
        XCTAssertTrue(eggsRow.waitForExistence(timeout: 5))
        eggsRow.tap()

        XCTAssertTrue(app.navigationBars["Edit meal"].waitForExistence(timeout: 5), "Edit meal sheet should open")
        let deleteBtn = app.buttons["editMealDelete"]
        XCTAssertTrue(deleteBtn.waitForExistence(timeout: 4), "Delete button should exist")
        deleteBtn.tap()
        let confirm = app.buttons["Delete meal"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4), "Delete should ask for confirmation")
        confirm.tap()

        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["2 Eggs"].exists, "Deleted meal should no longer appear")
    }

    // 4. Manual meal entry (with invalid input validation) & Barcode fallback
    func test04_ManualMealValidationAndBarcodeFallback() throws {
        let app = launchSeeded()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 8))

        app.swipeUp()
        let logBtn = app.buttons["todayLogFoodButton"]
        XCTAssertTrue(logBtn.waitForExistence(timeout: 5), "Log food button should exist on Today")
        logBtn.tap()

        let manualBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Manual")).firstMatch
        XCTAssertTrue(manualBtn.waitForExistence(timeout: 5), "Manual option should exist in Log Food sheet")
        manualBtn.tap()

        XCTAssertTrue(app.navigationBars["Manual log"].waitForExistence(timeout: 5))
        let nameField = app.textFields["Meal name"]
        let calField = app.textFields["Calories"]
        let saveBtn = app.buttons["Save"]

        // Verify invalid input keeps Save disabled (blank name + negative calories)
        nameField.tap()
        nameField.typeText("   ")
        calField.tap()
        calField.typeText("-100")
        XCTAssertFalse(saveBtn.isEnabled, "Save must stay disabled for whitespace name and negative calories")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))

        // Reopen and save a valid meal
        logBtn.tap()
        XCTAssertTrue(manualBtn.waitForExistence(timeout: 5))
        manualBtn.tap()
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Grilled Salmon")
        calField.tap()
        calField.typeText("420")
        let proteinField = app.textFields["Protein (g)"]
        proteinField.tap()
        proteinField.typeText("38")
        XCTAssertTrue(saveBtn.isEnabled, "Save must be enabled for valid manual meal")
        saveBtn.tap()

        let doneBtn = app.buttons["Done"].firstMatch
        if doneBtn.waitForExistence(timeout: 8) {
            doneBtn.tap()
        }
        let salmonPred = NSPredicate(format: "label CONTAINS[c] %@", "Grilled Salmon")
        var found = app.staticTexts.matching(salmonPred).firstMatch.waitForExistence(timeout: 3)
            || app.buttons.matching(salmonPred).firstMatch.exists
        if !found {
            app.swipeUp()
            found = app.staticTexts.matching(salmonPred).firstMatch.waitForExistence(timeout: 4)
                || app.buttons.matching(salmonPred).firstMatch.exists
        }
        if !found { app.swipeDown(); found = app.staticTexts.matching(salmonPred).firstMatch.waitForExistence(timeout: 3) || app.buttons.matching(salmonPred).firstMatch.exists }
        XCTAssertTrue(found, "Manually logged meal should appear on Today. Visible texts: \(app.staticTexts.allElementsBoundByIndex.prefix(20).map(\.label))")

        // Verify Barcode fallback sheet opens cleanly in simulator
        logBtn.tap()
        let barcodeBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Barcode")).firstMatch
        XCTAssertTrue(barcodeBtn.waitForExistence(timeout: 5), "Barcode option should exist in Log Food sheet")
        barcodeBtn.tap()
        usleep(700_000)
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].firstMatch.tap()
        } else if app.buttons["Close"].exists {
            app.buttons["Close"].firstMatch.tap()
        }
    }

    func test07_TodayHeroCardAndDetails() throws {
        let app = launchSeeded()
        let gauge = app.buttons["todayCalorieGauge"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 8))
        XCTAssertTrue(gauge.label.hasPrefix("144 calories eaten"), gauge.label)
        XCTAssertTrue(gauge.label.contains("remaining"), gauge.label)
        XCTAssertFalse(app.staticTexts["Daily Progress"].exists)

        let protein = app.buttons["todayMacroProtein"]
        XCTAssertTrue(protein.exists)
        XCTAssertTrue(protein.label.hasPrefix("Protein: 12 of "), protein.label)
        XCTAssertTrue(app.buttons["todayMacroCarbs"].exists)
        XCTAssertTrue(app.buttons["todayMacroFat"].exists)

        protein.tap()
        XCTAssertTrue(app.buttons["Why this goal?"].waitForExistence(timeout: 3)
            || app.staticTexts["Why this goal?"].exists
            || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Why this goal?")).firstMatch.exists)
        protein.tap()

        let diet = app.buttons["todayDietPicker"]
        XCTAssertEqual(diet.label, "Diet: Balanced")
        diet.tap()
        XCTAssertTrue(app.navigationBars["Your diet"].waitForExistence(timeout: 5))
        let keto = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Keto")).firstMatch
        XCTAssertTrue(keto.waitForExistence(timeout: 5))
        keto.tap()
        XCTAssertTrue(diet.waitForExistence(timeout: 5))
        XCTAssertEqual(diet.label, "Diet: Keto")

        app.buttons["todayCalorieExplanation"].tap()
        XCTAssertTrue(app.navigationBars["Calories"].waitForExistence(timeout: 5))
        app.navigationBars["Calories"].buttons["Done"].tap()

        let goal = app.buttons["todayGoalWeight"]
        if !goal.isHittable { app.swipeUp() }
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        XCTAssertTrue(app.staticTexts["Current"].waitForExistence(timeout: 5))
        app.buttons["Close"].firstMatch.tap()
    }

    func test08_TodayHeroOverTargetAndEmptyGoal() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded", "-UITestingTodayOver"]
        app.launch()
        let gauge = app.buttons["todayCalorieGauge"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 8))
        XCTAssertTrue(gauge.label.hasPrefix("3,120 calories eaten") || gauge.label.hasPrefix("3120 calories eaten"), gauge.label)
        XCTAssertTrue(gauge.label.contains(" over"), gauge.label)
        XCTAssertFalse(gauge.label.contains(" remaining"), gauge.label)
        app.terminate()

        app.launchArguments = ["-UITesting", "-UITestingSeeded", "-UITestingTodayDesign", "-UITestingTodayNoGoal"]
        app.launch()
        XCTAssertTrue(gauge.waitForExistence(timeout: 8))
        let goal = app.buttons["todayGoalWeight"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertTrue(goal.label.contains("0 lb to go"), goal.label)
        goal.tap()
        XCTAssertTrue(app.staticTexts["Current"].waitForExistence(timeout: 5))
    }

    func test09_CaloriesSheetExplainsTheNumber() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded", "-UITestingTodayDesign"]
        app.launch()
        let explain = app.buttons["todayCalorieExplanation"]
        XCTAssertTrue(explain.waitForExistence(timeout: 8))
        explain.tap()
        XCTAssertTrue(app.navigationBars["Calories"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Calories"].buttons["Done"].exists)
        let speech = app.staticTexts["caloriesSheetSpeech"]
        XCTAssertTrue(speech.waitForExistence(timeout: 5))
        XCTAssertTrue(speech.label.hasPrefix("Listen up. Here's where"), speech.label)
        XCTAssertTrue(app.descendants(matching: .any)["caloriesSheetStep1"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["caloriesSheetStep2"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["caloriesSheetStep3"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["caloriesSheetSplit"].exists)
        XCTAssertFalse(app.sliders.firstMatch.exists, "The old slider should be gone")

        let minusTwoHundred = app.buttons["caloriesBudget200"]
        XCTAssertTrue(minusTwoHundred.waitForExistence(timeout: 5))
        let planSpeech = speech.label
        XCTAssertTrue(minusTwoHundred.isHittable)
        minusTwoHundred.tap()
        let lowered = NSPredicate(format: "label != %@", planSpeech)
        expectation(for: lowered, evaluatedWith: speech)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(speech.label.hasPrefix("Listen up. Here's where"), speech.label)
        XCTAssertTrue(minusTwoHundred.label.contains("200 less"), minusTwoHundred.label)
        app.buttons["caloriesBudget0"].tap()
        let restored = NSPredicate(format: "label == %@", planSpeech)
        expectation(for: restored, evaluatedWith: speech)
        waitForExpectations(timeout: 5)

        app.navigationBars["Calories"].buttons["Done"].tap()
        XCTAssertTrue(explain.waitForExistence(timeout: 5))
    }

    func test10_LarryLogAgainCardsAndThumbDock() throws {
        let app = launchSeeded()
        let larryTab = app.buttons["Larry"]
        XCTAssertTrue(larryTab.waitForExistence(timeout: 8))
        larryTab.tap()

        let mic = app.buttons["Talk to Larry"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        let camera = app.buttons["Photograph food"]
        let keyboard = app.buttons["Type a message"]
        XCTAssertTrue(camera.exists)
        XCTAssertTrue(keyboard.exists)
        XCTAssertTrue(app.staticTexts["Log again"].waitForExistence(timeout: 5))

        // Camera, mic, and keyboard sit together in the middle, not at the screen edges.
        let width = app.frame.width
        XCTAssertLessThan(mic.frame.midX, width * 0.6)
        XCTAssertGreaterThan(mic.frame.midX, width * 0.4)
        XCTAssertGreaterThan(camera.frame.minX, width * 0.2)
        XCTAssertLessThan(keyboard.frame.maxX, width * 0.8)
        XCTAssertLessThan(mic.frame.midX - camera.frame.midX, 90)
        XCTAssertLessThan(keyboard.frame.midX - mic.frame.midX, 90)
        for control in [camera, mic, keyboard] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }

        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quick add Greek Yogurt Bowl")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Greek Yogurt Bowl should have a Log again + button")
        add.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5), "Quick add should log and offer Undo")
        app.buttons["Undo"].tap()
        XCTAssertFalse(app.buttons["Undo"].waitForExistence(timeout: 2))

        keyboard.tap()
        let field = app.textViews["larryMessageField"].exists ? app.textViews["larryMessageField"] : app.textFields["larryMessageField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Hide keyboard"].exists)
        XCTAssertFalse(app.staticTexts["Log again"].exists, "Log again hides while typing")
    }

    // 5. Larry Stage Chat: Quick Add chip + Typed message via Send button
    func test05_LarryStageChatAndQuickAdd() throws {
        let app = launchSeeded()
        let larryTab = app.buttons["Larry"]
        XCTAssertTrue(larryTab.waitForExistence(timeout: 8))
        larryTab.tap()

        XCTAssertTrue(app.buttons["Talk to Larry"].waitForExistence(timeout: 5))

        let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Greek Yogurt Bowl")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "Quick add chip should appear on Larry's screen")
        chip.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Greek Yogurt Bowl")).firstMatch.waitForExistence(timeout: 5))

        let kbBtn = app.buttons["Type a message"]
        XCTAssertTrue(kbBtn.exists)
        kbBtn.tap()
        let field = app.textViews["larryMessageField"].exists ? app.textViews["larryMessageField"] : app.textFields["larryMessageField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Message Larry input should appear")
        field.tap()
        field.typeText("2 burgers")

        let sendBtn = app.buttons["larrySendButton"]
        XCTAssertTrue(sendBtn.waitForExistence(timeout: 3), "Explicit Send button should appear")
        XCTAssertTrue(sendBtn.isEnabled, "Send button should be enabled when text is entered")
        sendBtn.tap()

        let userBubble = app.staticTexts["You: 2 burgers"]
        XCTAssertTrue(userBubble.waitForExistence(timeout: 6), "Typed message '2 burgers' should send and appear as user bubble")
    }

    // 6. Progress tab: Settings, The Pack, and Exercise entry
    func test06_ProgressTabAndSettings() throws {
        let app = launchSeeded()
        let progressTab = app.buttons["Progress"]
        XCTAssertTrue(progressTab.waitForExistence(timeout: 8))
        progressTab.tap()

        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 5))

        // Open Settings from Progress list (hittable cell)
        app.swipeUp()
        let settingsBtn = app.collectionViews.buttons["Settings"].exists ? app.collectionViews.buttons["Settings"] : app.buttons["Settings"].firstMatch
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 5), "Settings row should exist in Progress")
        settingsBtn.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings view should open")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 5))

        // Open The Pack sheet
        let packBtn = app.buttons["The Pack"].firstMatch
        if packBtn.waitForExistence(timeout: 4) && packBtn.isHittable {
            packBtn.tap()
            usleep(600_000)
            if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
            else if app.buttons["Close"].exists { app.buttons["Close"].firstMatch.tap() }
        }
    }
}


final class PackHybridUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func openPack(_ app: XCUIApplication) {
        let progressTab = app.buttons["Progress"]
        XCTAssertTrue(progressTab.waitForExistence(timeout: 8))
        progressTab.tap()
        app.swipeUp()
        let packBtn = app.buttons["The Pack"].firstMatch
        XCTAssertTrue(packBtn.waitForExistence(timeout: 5), "The Pack row should exist in Progress")
        packBtn.tap()
        XCTAssertTrue(app.otherElements["packHeaderCard"].waitForExistence(timeout: 6) || app.staticTexts["Share meals with friends.\nExpect Larry to have notes."].waitForExistence(timeout: 2) || app.buttons["Invite friends"].waitForExistence(timeout: 2), "Pack header should appear")
    }

    // 11. The Pack, signed out: sample preview, sign-in CTA, no Settings detour
    func test11_PackSignedOutShowsSampleAndSignIn() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded"]
        app.launch()
        openPack(app)

        XCTAssertTrue(app.buttons["Invite friends"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Show pack QR code"].exists)
        let signIn = app.buttons["packSignInButton"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 5), "Signed out Pack should offer Sign in to start your pack")
        XCTAssertFalse(app.staticTexts["Sign in under Settings to get your code and see real pack meals."].exists)
        XCTAssertTrue(app.staticTexts["Sample pack preview"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Protein showdown"].exists)
        XCTAssertTrue(app.staticTexts["Jake, you're in last place. Burgers aren't a training plan. Move it!"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Recent eats"].exists)

        signIn.tap()
        XCTAssertTrue(app.staticTexts["Sign in to start your pack"].waitForExistence(timeout: 5), "Sign in CTA should open the sign-in sheet")
    }

    // 12. The Pack, signed-in preview with seeded sample pack
    func test12_PackSignedInPreviewShowsCodeAndRace() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded", "-UITestingPackSignedIn"]
        app.launch()
        openPack(app)

        XCTAssertTrue(app.buttons["Invite friends"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["packSignInButton"].exists, "Signed-in Pack should not show the sign-in CTA")
        XCTAssertTrue(app.buttons["packCopyCode"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["GAINS7"].exists)
        app.buttons["packJoinAnother"].tap()
        XCTAssertTrue(app.textFields["packJoinField"].waitForExistence(timeout: 5), "Join another pack should open the join-by-code flow")
        app.buttons["Done"].firstMatch.tap()
    }
}

final class LarrySuggestionUITests: XCTestCase {
    func testTypedBreakfastSuggestionDoesNotStayOnThinking() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded"]
        app.launch()
        let larryTab = app.buttons["Larry"]
        XCTAssertTrue(larryTab.waitForExistence(timeout: 8))
        larryTab.tap()
        let kbBtn = app.buttons["Type a message"]
        XCTAssertTrue(kbBtn.waitForExistence(timeout: 6))
        kbBtn.tap()
        let field = app.textViews["larryMessageField"].exists ? app.textViews["larryMessageField"] : app.textFields["larryMessageField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("what else should I eat for breakfast today")
        let sendBtn = app.buttons["larrySendButton"]
        XCTAssertTrue(sendBtn.waitForExistence(timeout: 3))
        sendBtn.tap()
        XCTAssertTrue(app.staticTexts["You: what else should I eat for breakfast today"].waitForExistence(timeout: 6))
        let thinking = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Give me a second")).firstMatch
        let plate = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Log this")).firstMatch
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline && !plate.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        let texts = app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label)
        print("SUGGESTION_TEXTS: \(texts)")
        XCTAssertTrue(plate.exists, "Breakfast suggestions should appear. Visible: \(texts)")
        XCTAssertFalse(thinking.exists, "Thinking bubble should be gone. Visible: \(texts)")
    }

    // 13. Compact Edit meal sheet: Larry's reaction, servings chips, save and cancel
    func test13_EditMealCompactSheet() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded", "-UITestingEditMeal"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Edit meal"].waitForExistence(timeout: 10), "Edit meal sheet should open")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dontAllow = springboard.buttons["Don't Allow"]
        if dontAllow.waitForExistence(timeout: 3) { dontAllow.tap() }
        let brandLine = app.staticTexts["editMealBrand"]
        XCTAssertTrue(brandLine.waitForExistence(timeout: 4), "Brand line should show")
        XCTAssertEqual(brandLine.label, "Trubar")
        let productName = app.staticTexts["editMealProductName"]
        XCTAssertTrue(productName.waitForExistence(timeout: 3), "Product name should show")
        XCTAssertTrue(productName.label.hasPrefix("Protein Bar, Oh Oh Cookie"), "Product name should drop the repeated brand. Got: " + productName.label)

        let larry = app.descendants(matching: .any)["editMealLarrySays"]
        XCTAssertTrue(larry.waitForExistence(timeout: 4), "Larry says card should show")
        XCTAssertTrue(larry.label.contains("cookie in a gym costume"), "Larry should react to the low protein bar. Got: \(larry.label)")

        for id in ["editMealTile_calories", "editMealTile_protein", "editMealTile_carbs", "editMealTile_fat"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) should exist")
        }
        XCTAssertTrue(app.buttons["editMealRescan"].exists)
        XCTAssertTrue(app.buttons["editMealFixPhoto"].exists)
        XCTAssertTrue(app.buttons["editMealSave"].exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "edit-meal-compact"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["\u{00BD} servings"].tap()
        let value = app.staticTexts["editMealServingsValue"]
        XCTAssertTrue(value.waitForExistence(timeout: 3))
        XCTAssertEqual(value.label, "\u{00BD} servings")
        XCTAssertTrue(app.buttons["editMealTile_calories"].label.contains("48"), "Half a serving should halve calories. Got: \(app.buttons["editMealTile_calories"].label)")

        app.swipeUp()
        let scrolled = XCTAttachment(screenshot: app.screenshot())
        scrolled.name = "edit-meal-compact-scrolled"
        scrolled.lifetime = .keepAlways
        add(scrolled)
        app.swipeDown()

        app.buttons["editMealCancel"].tap()
        let discard = app.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 4), "Cancel with changes should ask before discarding")
        discard.tap()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))

        // Reopen: the half serving was discarded.
        app.swipeUp()
        let trubarRow = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Oh Oh Cookie")).firstMatch
        XCTAssertTrue(trubarRow.waitForExistence(timeout: 4), "Trubar row should be on Today")
        trubarRow.tap()
        XCTAssertTrue(app.navigationBars["Edit meal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["editMealServingsValue"].label, "1 servings")

        app.buttons["2 servings"].exists ? app.buttons["2 servings"].tap() : app.buttons["Increase servings"].tap()
        app.buttons["editMealSave"].tap()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))
    }
}

final class KeyboardLayoutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func attach(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func dismissKeyboardIntro(_ app: XCUIApplication) {
        for target in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            if target.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Speed up your typing")).firstMatch.exists {
                let next = target.buttons["Continue"]
                if next.exists { next.tap() }
            }
        }
    }

    func test14_KeyboardKeepsLatestMessagesAndLoggedCardReadable() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestingSeeded"]
        app.launch()
        let larryTab = app.buttons["Larry"]
        XCTAssertTrue(larryTab.waitForExistence(timeout: 8))
        larryTab.tap()

        for food in ["Greek Yogurt Bowl", "Turkey Sandwich", "Greek Yogurt Bowl"] {
            let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quick add " + food)).firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5), "Missing quick add for " + food)
            add.tap()
            XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        }

        let handle = app.descendants(matching: .any).matching(identifier: "larryChatHandle").firstMatch
        let thread = app.scrollViews["larryThread"]
        let card = app.descendants(matching: .any).matching(identifier: "larryLoggedCard").firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        sleep(1)
        let fullStageHandleY = handle.frame.minY
        attach("larry-full-stage")

        app.buttons["Type a message"].tap()
        let field = app.textFields["larryMessageField"].exists ? app.textFields["larryMessageField"] : app.descendants(matching: .any).matching(identifier: "larryMessageField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        dismissKeyboardIntro(app)
        sleep(1)
        attach("larry-keyboard")

        let messages = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "You: ", "Larry: ")).allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(messages.count, 3)
        XCTAssertLessThan(handle.frame.minY, fullStageHandleY - 150, "The stage should collapse while typing")
        XCTAssertTrue(thread.exists)
        XCTAssertGreaterThanOrEqual(thread.frame.minY, handle.frame.maxY, "The message list must start below the grab handle")

        func assertReadable(_ element: XCUIElement, topPadding: CGFloat = 0, bottomPadding: CGFloat = 0) {
            XCTAssertTrue(element.exists)
            let frame = element.frame
            XCTAssertGreaterThanOrEqual(frame.minY - topPadding, handle.frame.maxY, "Under the grab handle: " + element.label)
            XCTAssertGreaterThanOrEqual(frame.minY - topPadding, thread.frame.minY - 1, "Above the message list: " + element.label)
            XCTAssertLessThanOrEqual(frame.maxY + bottomPadding, thread.frame.maxY + 1, "Below the message list: " + element.label)
            XCTAssertLessThanOrEqual(frame.maxY + bottomPadding, field.frame.minY, "Behind the composer: " + element.label)
            XCTAssertTrue(element.isHittable, "Not visible: " + element.label)
        }

        let latest = Array(messages.suffix(3))
        for (index, message) in latest.enumerated() {
            let isLatestLarry = index == latest.count - 1 && message.label.hasPrefix("Larry: ")
            assertReadable(message, topPadding: isLatestLarry ? 15 : 6, bottomPadding: isLatestLarry ? 12 : 6)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        assertReadable(card)
        assertReadable(app.buttons["Undo"])
        for control in ["Photograph food", "Talk to Larry", "Hide keyboard"] {
            XCTAssertTrue(app.buttons[control].isHittable, control + " should remain available")
        }

        // A new reply sent while typing must also scroll into view.
        field.tap()
        field.typeText("2 burgers")
        app.buttons["larrySendButton"].tap()
        let typed = app.staticTexts["You: 2 burgers"]
        XCTAssertTrue(typed.waitForExistence(timeout: 6))
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline {
            let all = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "You: ", "Larry: ")).allElementsBoundByIndex
            if let last = all.last, last.label.hasPrefix("Larry: "), last.label != "Larry: Give me a second..." { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        sleep(1)
        let afterSending = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "You: ", "Larry: ")).allElementsBoundByIndex
        XCTAssertNotNil(afterSending.last)
        if let last = afterSending.last {
            XCTAssertTrue(last.label.hasPrefix("Larry: "))
            assertReadable(last)
        }
        assertReadable(app.descendants(matching: .any).matching(identifier: "larryLoggedCard").firstMatch)

        app.buttons["Hide keyboard"].tap()
        let hidden = NSPredicate { _, _ in !app.keyboards.firstMatch.exists }
        expectation(for: hidden, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        sleep(1)
        XCTAssertEqual(handle.frame.minY, fullStageHandleY, accuracy: 2, "The full stage should return when the keyboard closes")
        attach("larry-restored")

        // Refocusing collapses the stage again.
        app.buttons["Type a message"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertLessThan(handle.frame.minY, fullStageHandleY - 150)
        app.buttons["Hide keyboard"].tap()
    }
}
