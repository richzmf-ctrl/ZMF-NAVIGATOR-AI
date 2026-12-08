import XCTest
@testable import ZMFCore

final class NavigationTests: XCTestCase {
    func testStateMachineHappyPath() {
        var sm = NavigationStateMachine()
        XCTAssertTrue(sm.handle(.beginSearch))
        XCTAssertTrue(sm.handle(.routesReady))
        XCTAssertTrue(sm.handle(.start))
        XCTAssertEqual(sm.state, .navigating)
        XCTAssertTrue(sm.handle(.leftRoute))
        XCTAssertTrue(sm.handle(.rerouteRequested))
        XCTAssertTrue(sm.handle(.rerouteFailed(offline: true)))
        XCTAssertEqual(sm.state, .offline)
        XCTAssertTrue(sm.handle(.rerouteRequested))
        XCTAssertTrue(sm.handle(.rerouteSucceeded))
        XCTAssertTrue(sm.handle(.gpsLost))
        XCTAssertEqual(sm.state, .gpsUnavailable)
        XCTAssertTrue(sm.handle(.gpsRestored))
        XCTAssertTrue(sm.handle(.arrived))
        XCTAssertTrue(sm.handle(.end))
        XCTAssertEqual(sm.state, .ended)
    }

    func testStateMachineRejectsInvalidTransitions() {
        var sm = NavigationStateMachine()
        XCTAssertFalse(sm.handle(.start), "Cannot start without a route preview")
        XCTAssertFalse(sm.handle(.arrived))
        XCTAssertEqual(sm.state, .idle)
    }

    func testHaversineDistance() {
        // ~1 degree of latitude
        let d = Geo.distance(GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 1, longitude: 0))
        XCTAssertEqual(d, 111_195, accuracy: 200)
        XCTAssertEqual(Geo.bearing(from: GeoPoint(latitude: 0, longitude: 0), to: GeoPoint(latitude: 0, longitude: 1)), 90, accuracy: 0.01)
    }

    /// An L-shaped route: 1 km north, then 1 km east.
    func makeRoute() -> (Polyline, [RouteStep]) {
        let a = GeoPoint(latitude: 40.0, longitude: -75.0)
        let b = GeoPoint(latitude: 40.008993, longitude: -75.0)
        let c = GeoPoint(latitude: 40.008993, longitude: -74.988263)
        let line = Polyline([a, b, c])
        let steps = [
            RouteStep(instruction: "Head north on Oak Street", maneuver: .depart, distanceMeters: 1000, maneuverDistanceAlong: 0),
            RouteStep(instruction: "Turn right onto Main Street", maneuver: .right, distanceMeters: 1000, maneuverDistanceAlong: line.cumulative[1]),
            RouteStep(instruction: "Arrive at your destination", maneuver: .arrive, distanceMeters: 0, maneuverDistanceAlong: line.length),
        ]
        return (line, steps)
    }

    func testTrackerProgressAndManeuverDistance() {
        let (line, steps) = makeRoute()
        XCTAssertEqual(line.length, 2000, accuracy: 5)
        var tracker = RouteTracker(polyline: line, steps: steps, expectedTravelTime: 240)
        // 500 m north, 8 m off the centerline
        let p = line.coordinate(atDistance: 500)!
        let fix = LocationFix(coordinate: GeoPoint(latitude: p.latitude, longitude: p.longitude + 0.0001), horizontalAccuracy: 5, course: 0, speed: 13)
        let prog = tracker.update(with: fix)!
        XCTAssertEqual(prog.distanceAlong, 500, accuracy: 5)
        XCTAssertEqual(prog.distanceToNextManeuver, 500, accuracy: 6)
        XCTAssertEqual(prog.currentStepIndex, 1)
        XCTAssertEqual(prog.timeRemaining, 180, accuracy: 2)
        XCTAssertFalse(prog.isOffRoute)
        XCTAssertEqual(prog.gpsQuality, .excellent)
    }

    func testOffRouteNeedsConsecutiveFixes() {
        let (line, steps) = makeRoute()
        var tracker = RouteTracker(polyline: line, steps: steps, expectedTravelTime: 240)
        let p = line.coordinate(atDistance: 300)!
        let far = GeoPoint(latitude: p.latitude, longitude: p.longitude - 0.002) // ~170 m west
        let f = LocationFix(coordinate: far, horizontalAccuracy: 5, course: 0, speed: 10)
        XCTAssertFalse(tracker.update(with: f)!.isOffRoute)
        XCTAssertFalse(tracker.update(with: f)!.isOffRoute)
        XCTAssertTrue(tracker.update(with: f)!.isOffRoute)
    }

    func testInvalidGPSReturnsNil() {
        let (line, steps) = makeRoute()
        var tracker = RouteTracker(polyline: line, steps: steps, expectedTravelTime: 240)
        XCTAssertNil(tracker.update(with: LocationFix(coordinate: line.points[0], horizontalAccuracy: -1)))
    }

    func testArrival() {
        let (line, steps) = makeRoute()
        var tracker = RouteTracker(polyline: line, steps: steps, expectedTravelTime: 240)
        let end = line.coordinate(atDistance: line.length - 10)!
        XCTAssertTrue(tracker.update(with: LocationFix(coordinate: end, horizontalAccuracy: 5))!.hasArrived)
    }
}

final class AnnouncementTests: XCTestCase {
    func testSpokenDistances() {
        XCTAssertEqual(SpokenDistance.format(meters: 152.4, units: .imperial), "500 feet")
        XCTAssertEqual(SpokenDistance.format(meters: 800, units: .imperial), "half a mile")
        XCTAssertEqual(SpokenDistance.format(meters: 3218.7, units: .imperial), "2 miles")
        XCTAssertEqual(SpokenDistance.format(meters: 240, units: .metric), "250 meters")
        XCTAssertEqual(SpokenDistance.format(meters: 1500, units: .metric), "1.5 kilometers")
    }

    func testCoreTextIsDeterministicAndStylesNeverChangeIt() {
        let core = AnnouncementPlanner.coreText(instruction: "Turn right onto Main Street", distance: 152.4, units: .imperial)
        XCTAssertEqual(core, "In 500 feet, turn right onto Main Street.")
        XCTAssertEqual(AnnouncementPlanner.coreText(instruction: "Merge onto I-95 N", distance: nil, units: .imperial), "Merge onto I-95 N.")

        let steps = [
            RouteStep(instruction: "Head north", maneuver: .depart, distanceMeters: 100, maneuverDistanceAlong: 0),
            RouteStep(instruction: "Turn right onto Main Street", maneuver: .right, distanceMeters: 2000, maneuverDistanceAlong: 2000),
        ]
        for style in AnnouncementStyle.allCases where style != .silent {
            var planner = AnnouncementPlanner(style: style)
            let progress = RouteProgress(matchedCoordinate: GeoPoint(latitude: 0, longitude: 0), distanceAlong: 1850,
                                         distanceRemaining: 150, timeRemaining: 10, fractionComplete: 0.9, currentStepIndex: 1,
                                         distanceToNextManeuver: 150, crossTrackDistance: 0, isOffRoute: false, hasArrived: false,
                                         gpsQuality: .good, displayHeading: 0)
            let a = planner.announcement(for: progress, steps: steps, speed: 10)
            XCTAssertNotNil(a, "style \(style)")
            XCTAssertTrue(a!.spokenText.contains("turn right onto Main Street"), "style \(style) altered the instruction")
            // the same stage is never repeated
            XCTAssertNil(planner.announcement(for: progress, steps: steps, speed: 10))
        }
    }

    func testSilentStyleSpeaksNothing() {
        var planner = AnnouncementPlanner(style: .silent)
        let steps = [RouteStep(instruction: "Turn left", maneuver: .left, distanceMeters: 500, maneuverDistanceAlong: 100)]
        let progress = RouteProgress(matchedCoordinate: GeoPoint(latitude: 0, longitude: 0), distanceAlong: 50, distanceRemaining: 50,
                                     timeRemaining: 5, fractionComplete: 0.5, currentStepIndex: 0, distanceToNextManeuver: 50,
                                     crossTrackDistance: 0, isOffRoute: false, hasArrived: false, gpsQuality: .good, displayHeading: nil)
        XCTAssertNil(planner.announcement(for: progress, steps: steps, speed: 10))
    }

    func testPronunciation() {
        let dict = PronunciationDictionary(entries: ["Schuylkill": "SKOO-kill"])
        XCTAssertEqual(dict.apply(to: "Merge onto Schuylkill Expressway"), "Merge onto SKOO-kill Expressway")
    }
}

final class TravelTests: XCTestCase {
    func testDrivingCostGasoline() {
        var input = TripCostInput()
        input.oneWayMiles = 300
        input.roundTrip = true
        input.travelers = 3
        input.vehicle = VehicleProfile(name: "Car", powerTrain: .gasoline, milesPerGallon: 30, fuelPricePerGallon: 3.00)
        input.tolls = 10
        input.parking = 20
        let r = TripCostCalculator.calculate(input)
        // fuel: 600 mi / 30 mpg * $3 = $60; tolls 2 * 10 = 20; parking 20
        XCTAssertEqual(r.total, 100, accuracy: 0.001)
        XCTAssertEqual(r.perTraveler, 33.33, accuracy: 0.001)
        XCTAssertEqual(r.legs, 2)
    }

    func testElectricCostAndTaxes() {
        var input = TripCostInput()
        input.oneWayMiles = 100
        input.vehicle = VehicleProfile(name: "EV", powerTrain: .electric, milesPerKWh: 4, electricityPricePerKWh: 0.20)
        input.accommodationPerNight = 100
        input.nights = 2
        input.taxRate = 0.1
        let r = TripCostCalculator.calculate(input)
        // charging 100/4*0.2 = 5; lodging 200; tax 20
        XCTAssertEqual(r.total, 225, accuracy: 0.001)
    }

    func testUnavailablePriceCannotCarryAValue() {
        let o = TravelOption(kind: .train, provider: "Amtrak", summary: "", totalPrice: 50, fareStatus: .unavailable, durationMinutes: 120)
        XCTAssertNil(o.totalPrice)
        let o2 = TravelOption(kind: .train, provider: "Amtrak", summary: "", totalPrice: nil, fareStatus: .userEstimate, durationMinutes: 120)
        XCTAssertEqual(o2.fareStatus, .unavailable)
    }

    func testZeroBudgetOnlyIncludesVerifiedFree() {
        let req = TravelRequest(origin: "A", destination: "B", departure: Date(), mode: .zeroBudget)
        let opts = [
            TravelOption(kind: .walking, provider: "Walk", summary: "", totalPrice: 0, fareStatus: .calculatedEstimate, durationMinutes: 300),
            TravelOption(kind: .intercityBus, provider: "Bus", summary: "", totalPrice: nil, fareStatus: .unavailable, durationMinutes: 60),
            TravelOption(kind: .driving, provider: "Car", summary: "", totalPrice: 12, fareStatus: .calculatedEstimate, durationMinutes: 40),
        ]
        let ranked = TravelRanker.rank(opts, for: req)
        XCTAssertEqual(ranked.map(\.provider), ["Walk"])
    }

    func testCheapestPutsUnpricedLast() {
        let req = TravelRequest(origin: "A", destination: "B", departure: Date(), mode: .cheapest)
        let opts = [
            TravelOption(kind: .flight, provider: "Air", summary: "", totalPrice: nil, fareStatus: .unavailable, durationMinutes: 60),
            TravelOption(kind: .driving, provider: "Car", summary: "", totalPrice: 40, fareStatus: .calculatedEstimate, durationMinutes: 200),
            TravelOption(kind: .intercityBus, provider: "Bus", summary: "", totalPrice: 25, fareStatus: .userEstimate, durationMinutes: 260),
        ]
        XCTAssertEqual(TravelRanker.rank(opts, for: req).map(\.provider), ["Bus", "Car", "Air"])
        let fast = TravelRequest(origin: "A", destination: "B", departure: Date(), mode: .fastest)
        XCTAssertEqual(TravelRanker.rank(opts, for: fast).first?.provider, "Air")
    }

    func testFareAging() {
        let now = Date()
        XCTAssertEqual(FareStatus.liveVerified(retrievedAt: now.addingTimeInterval(-7200)).aged(now: now).label, "Cached fare")
    }

    func testBookingLinksAreValid() {
        let links = BookingLinkBuilder.links(for: TravelRequest(origin: "Philadelphia, PA", destination: "New York, NY", departure: Date()))
        XCTAssertGreaterThanOrEqual(links.count, 5)
        XCTAssertTrue(links.allSatisfy { $0.url.scheme == "https" })
    }
}

final class AudioTests: XCTestCase {
    func synthSpeechLike(seconds: Double, rate: Int = 16_000, noise: Float = 0.001) -> [Float] {
        var rng = SeededRandom(seed: 3)
        let n = Int(seconds * Double(rate))
        return (0..<n).map { i in
            let t = Float(i) / Float(rate)
            // 0.6 s "syllable" bursts separated by 0.2 s of near-silence
            let on = (t.truncatingRemainder(dividingBy: 0.8)) < 0.6
            let tone = on ? 0.3 * sin(2 * .pi * 140 * t) + 0.1 * sin(2 * .pi * 280 * t) : 0
            let nz = (Float(rng.next() % 2000) / 1000 - 1) * noise
            return tone + nz
        }
    }

    func testWAVRoundTrip() throws {
        let x: [Float] = [0, 0.5, -0.5, 0.25]
        let d = WAV.encode(samples: x, sampleRate: 24_000)
        let back = try WAV.decode(d)
        XCTAssertEqual(back.sampleRate, 24_000)
        XCTAssertEqual(back.samples.count, 4)
        XCTAssertEqual(back.samples[1], 0.5, accuracy: 0.001)
    }

    func testResample() {
        let x = [Float](repeating: 0.1, count: 48_000)
        XCTAssertEqual(DSP.resample(x, from: 48_000, to: 24_000).count, 24_000)
    }

    func testQualityAnalysisOnCleanSpeechLikeSignal() {
        let x = synthSpeechLike(seconds: 8)
        let r = ReferenceAudioAnalyzer.analyze(x, sampleRate: 16_000)
        XCTAssertGreaterThan(r.speechSeconds, 4)
        XCTAssertGreaterThan(r.estimatedSNRdB, 30)
        XCTAssertFalse(r.issues.contains(.clipping))
        XCTAssertFalse(r.issues.contains(.tooShort))
        if let f0 = r.medianPitchHz { XCTAssertEqual(f0, 140, accuracy: 15) }
    }

    func testDetectsClippingAndShortness() {
        let x = [Float](repeating: 1.0, count: 16_000)
        let r = ReferenceAudioAnalyzer.analyze(x, sampleRate: 16_000)
        XCTAssertTrue(r.issues.contains(.clipping))
        XCTAssertTrue(r.issues.contains(.tooShort))
    }

    func testBestWindowIsBounded() {
        let silence = [Float](repeating: 0, count: 16_000 * 10)
        let speech = synthSpeechLike(seconds: 12)
        let x = silence + speech
        let w = ReferenceAudioAnalyzer.bestWindow(x, sampleRate: 16_000, maxSeconds: 10)
        XCTAssertLessThanOrEqual(w.count, 160_000)
        XCTAssertGreaterThanOrEqual(w.lowerBound, 150_000, "window should skip the leading silence")
    }
}

final class MusicTests: XCTestCase {
    func testCompositionIsDeterministic() {
        let a = ProceduralComposer.compose(CompositionRequest(preset: .pop, seed: 42, targetSeconds: 30))
        let b = ProceduralComposer.compose(CompositionRequest(preset: .pop, seed: 42, targetSeconds: 30))
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.tracks.contains { $0.isDrums })
        XCTAssertFalse(a.tracks.first { $0.name == "Lead" }!.notes.isEmpty)
    }

    func testAllPresetsCompose() {
        for p in MusicPreset.allCases {
            let c = ProceduralComposer.compose(CompositionRequest(preset: p, seed: 7, targetSeconds: 20))
            XCTAssertGreaterThanOrEqual(c.bars, 8)
            XCTAssertTrue(c.tracks.allSatisfy { $0.notes.allSatisfy { (0...127).contains($0.pitch) } }, "\(p)")
        }
    }

    func testMIDIFileStructure() {
        let c = ProceduralComposer.compose(CompositionRequest(preset: .electronic, seed: 1, targetSeconds: 15))
        let d = [UInt8](MIDIWriter.write(c))
        XCTAssertEqual(String(decoding: d[0..<4], as: UTF8.self), "MThd")
        XCTAssertEqual(Int(d[10]) << 8 | Int(d[11]), c.tracks.count + 1)
        XCTAssertEqual(MIDIWriter.vlq(0x0FFFFFFF), [0xFF, 0xFF, 0xFF, 0x7F])
        XCTAssertEqual(MIDIWriter.vlq(0x40), [0x40])
    }

    func testRendererProducesBoundedAudio() {
        let c = ProceduralComposer.compose(CompositionRequest(preset: .christmas, seed: 9, targetSeconds: 10))
        let pcm = MusicRenderer.render(c, sampleRate: 22_050, maxSeconds: 4)
        XCTAssertEqual(pcm.count, 4 * 22_050 * 2)
        XCTAssertGreaterThan(DSP.peak(pcm), 0.05)
        XCTAssertLessThanOrEqual(DSP.peak(pcm), 1.0)
    }
}

final class ManuscriptTests: XCTestCase {
    let sample = """
    # The Long Road

    Chapter 1
    The car hummed along the highway. "Are we there yet?" Mia asked.
    "Not even close," said Leo, grinning.
    Leo said, "But the view is worth it."

    Chapter 2
    Night fell over the desert.
    """

    func testChapterDetection() {
        let ch = ManuscriptParser.chapters(in: sample)
        XCTAssertEqual(ch.map(\.title), ["Chapter 1", "Chapter 2"])
    }

    func testDialogueAttribution() {
        let ch = ManuscriptParser.chapters(in: sample)
        let segs = ManuscriptParser.segments(ch[0].body)
        let dialogue = segs.filter { $0.kind == .dialogue }
        XCTAssertEqual(dialogue.map { $0.speaker ?? "?" }, ["Mia", "Leo", "Leo"])
        XCTAssertEqual(ManuscriptParser.characters(in: segs).first?.name, "Leo")
    }

    func testChunksRespectLimit() {
        let text = String(repeating: "This is a sentence that goes on. ", count: 40)
        let chunks = ManuscriptParser.chunks(text, maxCharacters: 120)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 120 })
        XCTAssertEqual(chunks.joined(separator: " ").split(separator: " ").count, text.split(separator: " ").count)
    }

    func testStoredZipEPUB() throws {
        let files: [(String, String)] = [
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", #"<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>"#),
            ("OEBPS/content.opf", #"<package><metadata><dc:title>Test Book</dc:title></metadata><manifest><item id="c1" href="c1.xhtml"/></manifest><spine><itemref idref="c1"/></spine></package>"#),
            ("OEBPS/c1.xhtml", "<html><body><h1>Chapter 1</h1><p>Hello &amp; welcome.</p></body></html>"),
        ]
        let zip = try ZipArchive(data: makeStoredZip(files), inflater: nil)
        let book = try EPUBReader.read(zip)
        XCTAssertEqual(book.title, "Test Book")
        XCTAssertTrue(book.text.contains("Hello & welcome."))
        XCTAssertEqual(ManuscriptParser.chapters(in: book.text).first?.title, "Chapter 1")
    }

    func makeStoredZip(_ files: [(String, String)]) -> Data {
        var out: [UInt8] = [], central: [UInt8] = []
        func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func le32(_ v: Int) -> [UInt8] { le16(v & 0xFFFF) + le16((v >> 16) & 0xFFFF) }
        for (name, body) in files {
            let n = Array(name.utf8), b = Array(body.utf8)
            let offset = out.count
            out += le32(0x04034B50) + le16(20) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(b.count) + le32(b.count) + le16(n.count) + le16(0) + n + b
            central += le32(0x02014B50) + le16(20) + le16(20) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(b.count) + le32(b.count)
            central += le16(n.count) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + n
        }
        let cdOffset = out.count
        out += central
        out += le32(0x06054B50) + le16(0) + le16(0) + le16(files.count) + le16(files.count) + le32(central.count) + le32(cdOffset) + le16(0)
        return Data(out)
    }
}

final class ProductionTests: XCTestCase {
    func testScriptParserKeepsKnownSpeakers() {
        let raw = """
        **Max:** Welcome to the show!
        Rae: Thanks, Max. (smiles) Today we talk about road trips.
        Narrator: this line has no speaker on the cast
        and this continues Rae's turn.
        """
        let lines = ScriptParser.parse(raw, speakers: ["Max", "Rae"])
        XCTAssertEqual(lines.map(\.speaker), ["Max", "Rae"])
        XCTAssertFalse(lines[1].text.contains("(smiles)"))
    }

    func testRepetitionGuard() {
        var g = RepetitionGuard()
        XCTAssertTrue(g.accept(ScriptLine(speaker: "A", text: "Welcome to the show, everyone.")))
        XCTAssertFalse(g.accept(ScriptLine(speaker: "B", text: "Welcome to the show again!")))
        XCTAssertTrue(g.accept(ScriptLine(speaker: "A", text: "The interstate system was planned in the fifties.")))
        XCTAssertFalse(g.accept(ScriptLine(speaker: "B", text: "The interstate system was planned in the fifties.")))
    }

    func testEpisodePlan() {
        let p = EpisodePlanner.plan(minutes: 25)
        XCTAssertEqual(p.targetWords, 3750)
        XCTAssertGreaterThanOrEqual(p.sections, 2)
    }

    func testJourneySchedulerFillsDuration() {
        let station = RadioStation.defaults()[9]
        let plan = JourneyScheduler.plan(durationSeconds: 3 * 3600, station: station, includeAudiobook: true)
        let total = plan.reduce(0) { $0 + $1.targetSeconds }
        XCTAssertEqual(total, 3 * 3600, accuracy: 60)
        XCTAssertEqual(plan.first?.kind, .stationID)
        XCTAssertEqual(plan.last?.kind, .arrival)
        let adjusted = JourneyScheduler.adjust(plan, playedCount: 3, newRemainingSeconds: 1800, station: station)
        XCTAssertEqual(Array(adjusted.prefix(3)), Array(plan.prefix(3)))
    }

    func testTenDefaultStations() {
        XCTAssertEqual(RadioStation.defaults().map(\.callsign).last, "ZMF 10")
    }
}

final class AssistantTests: XCTestCase {
    func testCommands() {
        XCTAssertEqual(CommandParser.parse("Find the cheapest way to New York City."),
                       .travelSearch(destination: "New York City", mode: .cheapest, budget: nil))
        XCTAssertEqual(CommandParser.parse("Take me somewhere interesting within a $50 budget."), .adventure(budget: 50))
        XCTAssertEqual(CommandParser.parse("Start my favorite radio station."), .playStation(query: "favorite"))
        XCTAssertEqual(CommandParser.parse("Create a podcast about Marvel movies."), .createPodcast(topic: "Marvel movies"))
        XCTAssertEqual(CommandParser.parse("Read the next chapter of my audiobook."), .readNextChapter)
        XCTAssertEqual(CommandParser.parse("Switch navigation to my own voice."), .switchNavigationVoice(profile: "self"))
        XCTAssertEqual(CommandParser.parse("Find a rest stop along my route."), .findAlongRoute(category: "rest stop"))
        XCTAssertEqual(CommandParser.parse("Navigate to 1600 Pennsylvania Ave"), .navigate(destination: "1600 Pennsylvania Ave"))
        XCTAssertEqual(CommandParser.parse("Take me home"), .navigate(destination: "Home"))
        if case .conversation = CommandParser.parse("Tell me about the Grand Canyon") {} else { XCTFail() }
    }

    // MARK: Power policy (V0.2.0 battery bug regression tests)

    func testLowPowerModeDoesNotBlockCloning() {
        // V0.1 bug: Low Power Mode with a full battery refused cloning with "Low battery".
        let c = DeviceConditions(battery: 0.92, charge: .unplugged, lowPowerMode: true)
        for preset in ProcessingPreset.allCases {
            let d = PowerPolicy.decide(.voiceCloning, size: .short, preset: preset, conditions: c)
            XCTAssertTrue(d.allowed, "\(preset) blocked cloning: \(d.reason ?? "")")
            XCTAssertEqual(d.mode, .eco)
            XCTAssertFalse((d.reason ?? "").lowercased().contains("low battery"))
        }
    }

    func testUnknownBatteryIsNotLowBattery() {
        XCTAssertNil(BatteryInterpretation.fraction(fromRaw: -1))
        XCTAssertEqual(BatteryInterpretation.fraction(fromRaw: 0.75), 0.75)
        XCTAssertEqual(BatteryInterpretation.percent(0.75), 75)
        let c = DeviceConditions(battery: nil, charge: .unknown)
        XCTAssertEqual(PowerPolicy.mode(c), .unknownBattery)
        XCTAssertTrue(PowerPolicy.decide(.voiceCloning, size: .short, preset: .balanced, conditions: c).allowed)
        XCTAssertTrue(PowerPolicy.decide(.speechSynthesis, size: .production, preset: .balanced, conditions: c).allowed)
        XCTAssertEqual(c.batteryDescription, "Battery information is unavailable")
    }

    func testBatteryModes() {
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 0.8)), .normal)
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 0.25)), .eco)
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 0.10)), .critical)
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 0.10, charge: .charging)), .charging)
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 1, charge: .full)), .charging)
        let critical = DeviceConditions(battery: 0.08)
        XCTAssertTrue(PowerPolicy.decide(.voiceCloning, size: .short, preset: .balanced, conditions: critical).allowed)
        let prod = PowerPolicy.decide(.speechSynthesis, size: .production, preset: .balanced, conditions: critical)
        XCTAssertEqual(prod.verdict, .pause)
        XCTAssertTrue(prod.reason!.contains("8%"))
        XCTAssertTrue(PowerPolicy.decide(.speechSynthesis, size: .production, preset: .balanced,
                                         conditions: DeviceConditions(battery: 0.08, charge: .charging)).allowed)
        // Eco preset no longer requires charging.
        XCTAssertTrue(PowerPolicy.decide(.voiceCloning, size: .short, preset: .eco, conditions: DeviceConditions(battery: 0.5)).allowed)
        // Configurable thresholds.
        let t = PowerThresholds(ecoBelow: 0.5, criticalBelow: 0.2)
        XCTAssertEqual(PowerPolicy.mode(DeviceConditions(battery: 0.4), thresholds: t), .eco)
    }

    func testThermalProtection() {
        let critical = DeviceConditions(thermal: .critical)
        XCTAssertEqual(PowerPolicy.decide(.voiceCloning, size: .short, preset: .studio, conditions: critical).verdict, .pause)
        let serious = DeviceConditions(thermal: .serious)
        XCTAssertEqual(PowerPolicy.decide(.speechSynthesis, size: .production, preset: .studio, conditions: serious).verdict, .pause)
        let short = PowerPolicy.decide(.voiceCloning, size: .short, preset: .balanced, conditions: serious)
        XCTAssertTrue(short.allowed)
        XCTAssertGreaterThanOrEqual(short.throttleSeconds, 2)
    }

    func testMemoryAndStorageAdmission() {
        let lowMem = DeviceConditions(availableMemoryMB: 300)
        let d = PowerPolicy.decide(.voiceCloning, size: .short, preset: .balanced, conditions: lowMem)
        XCTAssertEqual(d.verdict, .deny)
        XCTAssertTrue(d.reason!.contains("Insufficient available memory"))
        XCTAssertTrue(PowerPolicy.decide(.voiceCloning, size: .short, preset: .balanced,
                                         conditions: DeviceConditions(availableMemoryMB: nil)).allowed)
        XCTAssertEqual(PowerPolicy.decide(.speechSynthesis, size: .short, preset: .balanced,
                                          conditions: DeviceConditions(freeStorageMB: 50)).verdict, .deny)
    }

    func testEcoUsesSmallerChunks() {
        let normal = PowerPolicy.decide(.speechSynthesis, size: .standard, preset: .balanced, conditions: DeviceConditions(battery: 0.9))
        let eco = PowerPolicy.decide(.speechSynthesis, size: .standard, preset: .balanced, conditions: DeviceConditions(battery: 0.2))
        XCTAssertLessThan(eco.maxChunkCharacters, normal.maxChunkCharacters)
        XCTAssertTrue(eco.releaseIdleModels)
    }

    func testTextChunker() {
        let text = "Hello there. This is a longer sentence that keeps going and going, with commas, until it is quite long indeed! Short. " + String(repeating: "word ", count: 80)
        let chunks = TextChunker.chunks(text, maxCharacters: 60)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 60 })
        XCTAssertEqual(chunks.joined(separator: " ").split(separator: " ").count, text.split(separator: " ").count)
    }

    func testVoiceDiagnosticsAreActionable() {
        let missing = VoiceEngineStatus(modelFilesPresent: true, encoderPresent: false, engineInitialized: false)
        let f = VoiceDiagnostics.evaluate(engine: missing, conditions: DeviceConditions(battery: nil, lowPowerMode: true),
                                          reference: nil, preset: .balanced, networkAllowed: true)
        XCTAssertEqual(f.first?.title, "Voice encoder model is missing")
        XCTAssertTrue(f.contains { $0.title == "Battery information is unavailable" && $0.severity == .info })
        XCTAssertTrue(f.contains { $0.title == "Low Power Mode is on" && $0.severity == .info })
        let ready = VoiceEngineStatus(modelFilesPresent: true, encoderPresent: true, engineInitialized: true)
        let g = VoiceDiagnostics.evaluate(engine: ready, conditions: DeviceConditions(), reference: nil, preset: .balanced, networkAllowed: false)
        XCTAssertTrue(g.contains { $0.title == "Voice model is ready" })
        XCTAssertFalse(g.contains { $0.severity == .blocking })
    }

    // MARK: Voice performance

    func testWhisperIsNeverFaked() {
        let p = PerformanceResolver.plan(.whispering, capabilities: .pocketTTS, availableKeys: ["default"], hasWhisperRecordings: false)
        XCTAssertEqual(p.status, .substitute)
        XCTAssertTrue(p.label.contains("not a true whisper"))
        let rec = PerformanceResolver.plan(.whispering, capabilities: .pocketTTS, availableKeys: ["default"], hasWhisperRecordings: true)
        XCTAssertEqual(rec.rendering, .recordedClips)
        let ref = PerformanceResolver.plan(.whispering, capabilities: .pocketTTS, availableKeys: ["default", "whisper"], hasWhisperRecordings: false)
        XCTAssertEqual(ref.status, .experimental)
        XCTAssertEqual(ref.rendering, .synthesize(conditioningKey: "whisper"))
    }

    func testSingingUnavailableWithoutSingingModel() {
        let p = PerformanceResolver.plan(.singing, capabilities: .pocketTTS, availableKeys: ["default"], hasWhisperRecordings: false)
        XCTAssertEqual(p.rendering, .unavailable)
        XCTAssertEqual(p.status, .unavailable)
    }

    func testStyleUsesMatchingConditioning() {
        let p = PerformanceResolver.plan(.excitement, capabilities: .pocketTTS, availableKeys: ["default", "energetic"], hasWhisperRecordings: false)
        XCTAssertEqual(p.rendering, .synthesize(conditioningKey: "energetic"))
        XCTAssertEqual(p.status, .supported)
        let q = PerformanceResolver.plan(.excitement, capabilities: .pocketTTS, availableKeys: ["default"], hasWhisperRecordings: false)
        XCTAssertEqual(q.status, .substitute)
        XCTAssertEqual(PerformanceResolver.capabilitySummary(.pocketTTS, availableKeys: ["default"], hasWhisperRecordings: false).count,
                       PerformanceStyle.allCases.count)
    }

    // MARK: ASMR, soundstage and Final Cut

    func testTriggerLibraryHasFortyCategoriesAndEveryProceduralOneMakesSound() {
        XCTAssertGreaterThanOrEqual(TriggerKind.allCases.count, 40)
        for k in TriggerKind.allCases {
            let x = TriggerSynth.render(k, seconds: 12, sampleRate: 16_000, params: TriggerParams(intensity: 0.6, variation: 0.5, seed: 3))
            XCTAssertEqual(x.count, 12 * 16_000)
            XCTAssertTrue(x.allSatisfy { $0.isFinite }, "\(k) produced NaN/inf")
            let peak = x.reduce(0) { max($0, abs($1)) }
            if k.source == .procedural {
                XCTAssertGreaterThan(peak, 0.05, "\(k) is silent")
                XCTAssertLessThanOrEqual(peak, 0.51)
            } else {
                XCTAssertEqual(peak, 0, "voice-sourced trigger \(k) must not fake audio")
            }
        }
    }

    func testTriggersAreDeterministicPerSeed() {
        let a = TriggerSynth.render(.woodenTapping, seconds: 3, sampleRate: 16_000, params: TriggerParams(seed: 9))
        let b = TriggerSynth.render(.woodenTapping, seconds: 3, sampleRate: 16_000, params: TriggerParams(seed: 9))
        XCTAssertEqual(a, b)
    }

    private func energy(_ x: [Float]) -> Float { x.reduce(0) { $0 + $1 * $1 } }

    func testStereoPositioningLeftAndRight() {
        let sr = 16_000
        let tone = (0..<(sr * 2)).map { sinf(Float($0) * 0.2) * 0.3 }
        for mode in SpatialMode.allCases {
            let settings = MixSettings(sampleRate: sr, mic: .stereoASMR, room: .dry, spatial: mode, compression: false, masterFadeOut: 0)
            let left = SoundstageMixer(clips: ["t": tone], placements: [Placement(clip: "t", start: 0, duration: 2, pan: -1)], duration: 2, settings: settings)
            let lb = left.renderNext(frames: sr * 2)
            XCTAssertGreaterThan(energy(lb.left), energy(lb.right) * 4, "\(mode) left")
            let right = SoundstageMixer(clips: ["t": tone], placements: [Placement(clip: "t", start: 0, duration: 2, pan: 1)], duration: 2, settings: settings)
            let rb = right.renderNext(frames: sr * 2)
            XCTAssertGreaterThan(energy(rb.right), energy(rb.left) * 4, "\(mode) right")
        }
    }

    func testLimiterAndBlockRendering() {
        let sr = 16_000
        let loud = [Float](repeating: 0.9, count: sr)
        let settings = MixSettings(sampleRate: sr, mic: .podcast, room: .bedroom, ceilingDB: -6, masterFadeOut: 0.5)
        let mixer = SoundstageMixer(clips: ["a": loud, "b": loud],
                                    placements: [Placement(clip: "a", start: 0, duration: 3, loop: true), Placement(clip: "b", start: 1, duration: 2, loop: true)],
                                    duration: 3, settings: settings)
        var frames = 0
        var peak: Float = 0
        while !mixer.isFinished {
            let b = mixer.renderNext(frames: 4_000)
            frames += b.count
            peak = max(peak, b.peak)
        }
        XCTAssertEqual(frames, 3 * sr)
        XCTAssertLessThanOrEqual(peak, powf(10, -6 / 20) + 0.001)
    }

    func testOvernightPlanSeparatesVoiceFromAmbience() {
        let show = ASMRSlate.show("A18")!
        let host = CastMember(id: "h", name: "Zachary", role: .host, voiceID: "system:default")
        let (doc, summary) = ASMRPlanner.plan(show.makeConfig(), cast: [host])
        XCTAssertEqual(summary.targetSeconds, 8 * 3600)
        XCTAssertLessThanOrEqual(summary.plannedVoiceSeconds, 20 * 60 + 30)
        XCTAssertLessThanOrEqual(summary.contentSeconds, 60 * 60 + 200)
        XCTAssertGreaterThan(summary.extendedAmbienceSeconds, 6.5 * 3600)
        XCTAssertGreaterThan(summary.dialogueSegments, 0)
        XCTAssertEqual(doc.ambience, .rainfall)
        XCTAssertTrue(doc.segments.filter { $0.kind == .dialogue }.allSatisfy { $0.style == .whispering })
    }

    func testTriggerOnlyHasNoSpeech() {
        let c = ASMRSlate.show("A15")!.makeConfig()
        let (doc, summary) = ASMRPlanner.plan(c, cast: [])
        XCTAssertEqual(summary.dialogueSegments, 0)
        XCTAssertTrue(doc.segments.allSatisfy { $0.kind == .triggers })
        XCTAssertGreaterThan(summary.plannedTriggerSeconds, 20 * 60)
    }

    func testSlateHasEighteenShows() {
        XCTAssertEqual(ASMRSlate.shows.count, 18)
        XCTAssertEqual(Set(ASMRSlate.shows.map(\.code)).count, 18)
        XCTAssertTrue(ASMRSlate.show("A03")!.isSimulation)
    }

    func testMultiPerformerAlternatesAndTimelineMatchesTarget() {
        let a = CastMember(id: "a", name: "Zachary", role: .host, voiceID: "x", pan: -0.8)
        let b = CastMember(id: "b", name: "Nova", role: .guest, voiceID: "y", pan: 0.8)
        var (doc, _) = ASMRPlanner.plan(ASMRSlate.show("A16")!.makeConfig(), cast: [a, b])
        let speakers = doc.segments.compactMap(\.speakerID)
        XCTAssertTrue(speakers.contains("a") && speakers.contains("b"))
        // Pretend every dialogue segment was rendered.
        for i in doc.segments.indices where doc.segments[i].kind == .dialogue {
            doc.segments[i].audioFile = "seg\(i).wav"
            doc.segments[i].renderedSeconds = doc.segments[i].plannedSeconds
            doc.segments[i].status = .generated
        }
        doc.ending = .fadeToAmbience
        let tl = TimelineBuilder.build(doc)
        XCTAssertGreaterThanOrEqual(tl.duration, doc.targetMinutes * 60)
        XCTAssertLessThan(tl.duration, doc.targetMinutes * 60 + 120)
        XCTAssertTrue(tl.placements.contains { $0.track == "voice" && $0.pan < 0 })
        XCTAssertTrue(tl.placements.contains { $0.track == "voice" && $0.pan > 0 })
        XCTAssertTrue(tl.requiredClips.contains(TimelineBuilder.ambienceClip(doc.ambience!)))
    }

    func testEditingOneSegmentOnlyInvalidatesThatSegment() {
        var doc = ProductionDocument(division: .talkShow, title: "T", topic: "x", cast: [CastMember(id: "h", name: "H", role: .host, voiceID: "v")],
                                     segments: (0..<5).map { i in
                                         var s = ProductionSegment(kind: .dialogue, speakerID: "h", text: "Line \(i)")
                                         s.audioFile = "f\(i)"; s.renderedSeconds = 2; s.status = .approved
                                         return s
                                     }, targetMinutes: 1)
        let target = doc.segments[2].id
        doc.edit(target, text: "New line")
        XCTAssertEqual(doc.pendingVoiceSegments.map(\.id), [target])
        XCTAssertEqual(doc.segments.filter { $0.audioFile != nil }.count, 4)
        doc.setStatus(doc.segments[0].id, .removed)
        XCTAssertEqual(doc.activeSegments.count, 4)
    }

    func testASMRTimelineDropsLoudEffects() {
        let doc = ProductionDocument(division: .asmr, title: "Quiet", topic: "x", cast: [],
                                     segments: [ProductionSegment(kind: .effect, effect: .applause, plannedSeconds: 2),
                                                ProductionSegment(kind: .effect, effect: .chime, plannedSeconds: 2)],
                                     targetMinutes: 1, ending: .hardStop)
        let tl = TimelineBuilder.build(doc)
        XCTAssertFalse(tl.requiredClips.contains(TimelineBuilder.effectClip(.applause)))
        XCTAssertTrue(tl.requiredClips.contains(TimelineBuilder.effectClip(.chime)))
    }

    func testEffectsRender() {
        for e in SoundEffect.allCases {
            let x = EffectSynth.render(e, seconds: 1.5, sampleRate: 16_000)
            XCTAssertGreaterThan(x.reduce(0) { max($0, abs($1)) }, 0.1, "\(e)")
            XCTAssertTrue(x.allSatisfy { $0.isFinite })
        }
    }

    func testSeamlessLoopHasNoJumpAtTheSeam() {
        let sr = 16_000
        let x = TriggerSynth.loop(.rainfall, seconds: 6, sampleRate: sr, params: TriggerParams(seed: 4), crossfade: 1)
        XCTAssertEqual(x.count, 6 * sr)
        // The step across the loop point is no larger than typical sample-to-sample steps.
        let seam = abs(x[0] - x[x.count - 1])
        var steps: [Float] = []
        for i in stride(from: 1, to: x.count, by: 97) { steps.append(abs(x[i] - x[i - 1])) }
        let typical = steps.sorted()[steps.count * 99 / 100]
        XCTAssertLessThanOrEqual(seam, typical * 1.5 + 0.01)
    }

    func testFeatureRegistryHasNoDuplicateIDs() {
        let ids = FeatureRegistry.entries.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }
}

// MARK: - ZMF Music library

final class MusicLibraryTests: XCTestCase {
    func testAlbumsArtistsAndPlaylists() {
        var a = LibraryTrack(title: "B", artist: "Zed", album: "One", trackNumber: 2, duration: 100, fileName: "b.mp3")
        a.isFavorite = true
        let b = LibraryTrack(title: "A", artist: "Zed", album: "One", trackNumber: 1, duration: 80, fileName: "a.mp3")
        let c = LibraryTrack(title: "C", artist: "Amy", album: "Two", duration: 60, fileName: "c.flac")
        var lib = MusicLibraryIndex(tracks: [a, b, c])
        XCTAssertEqual(lib.albums.count, 2)
        XCTAssertEqual(lib.albums.first { $0.title == "One" }?.tracks.map(\.title), ["A", "B"])
        XCTAssertEqual(lib.artists.map(\.name), ["Amy", "Zed"])
        XCTAssertEqual(lib.favorites.map(\.title), ["B"])
        XCTAssertEqual(lib.search("amy").map(\.title), ["C"])
        let p = Playlist(name: "Mix")
        lib.playlists.append(p)
        lib.addToPlaylist(p.id, tracks: [a.id, c.id, a.id])
        XCTAssertEqual(lib.playlists[0].trackIDs, [a.id, c.id])
        lib.movePlaylistTrack(p.id, from: 1, to: 0)
        XCTAssertEqual(lib.playlists[0].trackIDs, [c.id, a.id])
        lib.remove(c.id)
        XCTAssertEqual(lib.playlists[0].trackIDs, [a.id])
        lib.markPlayed(a.id)
        XCTAssertEqual(lib.recentlyPlayed.map(\.id), [a.id])
    }

    func testLenientTrackDecoding() throws {
        let json = #"{"tracks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","fileName":"x.mp3"}],"playlists":[],"schemaVersion":1}"#
        let lib = try JSONDecoder().decode(MusicLibraryIndex.self, from: Data(json.utf8))
        XCTAssertEqual(lib.tracks.first?.title, "x.mp3")
        XCTAssertEqual(lib.tracks.first?.artist, "Unknown Artist")
    }

    func testFileNameMetadataAndFormats() {
        let m = FileNameMetadata.parse("03 - The Band - Night Song.mp3")
        XCTAssertEqual(m.track, 3)
        XCTAssertEqual(m.artist, "The Band")
        XCTAssertEqual(m.title, "Night Song")
        XCTAssertTrue(MusicLibraryIndex.isSupported("song.FLAC"))
        XCTAssertFalse(MusicLibraryIndex.isSupported("notes.txt"))
    }

    func testCollectionsAreCompleteAndDeterministic() {
        XCTAssertEqual(MusicCollections.all.map(\.code), (1...15).map { String(format: "M%02d", $0) })
        for c in MusicCollections.all { XCTAssertNotNil(c.note, "\(c.code) must disclose that it is instrumental") }
        let c = MusicCollections.collection("M07")!
        XCTAssertEqual(c.request(2), c.request(2))
        let comp = ProceduralComposer.compose(c.request(0, seconds: 20))
        XCTAssertTrue(comp.preset == .country || comp.preset == .acoustic)
        let pcm = MusicRenderer.render(comp, sampleRate: 22_050, maxSeconds: 4)
        XCTAssertGreaterThan(pcm.map(abs).max() ?? 0, 0.01)
    }
}

// MARK: - Mini-games and ZMF Originals

final class GameEngineTests: XCTestCase {
    let players = [GamePlayer(id: "u", name: "You", isUser: true), GamePlayer(id: "a", name: "Nova", skill: 0.9),
                   GamePlayer(id: "b", name: "Rex", skill: 0.2)]

    func testTwentyGamesEachHaveContentRulesAndFinish() {
        XCTAssertEqual(GameKind.allCases.count, 20)
        for k in GameKind.allCases {
            XCTAssertFalse(GameContent.prompts(k).isEmpty, "\(k) has no content")
            XCTAssertFalse(k.rules.isEmpty)
            XCTAssertGreaterThan(k.countdownSeconds, 0)
            let s = GameSession.autoPlay(k, players: players, seed: 42)
            XCTAssertEqual(s.phase, .finished, "\(k) did not finish")
            XCTAssertEqual(s.events.count, s.roundCount * players.count, "\(k) turn count")
            XCTAssertFalse(s.winners.isEmpty)
            let script = GameScript.lines(s, hostID: "host")
            XCTAssertTrue(script.contains(.effect(.applause)))
        }
    }

    func testExactAnswerScoringAndTurns() {
        var s = GameSession(kind: .rapidFire, players: players, rounds: 2, seed: 3)
        let answer = s.currentPrompt!.answers[0]
        XCTAssertEqual(s.currentPlayer?.id, "u")
        XCTAssertEqual(s.submit(answer.uppercased()).points, 1)
        XCTAssertEqual(s.currentPlayer?.id, "a")
        XCTAssertEqual(s.submit("definitely wrong").points, 0)
        s.submit("")
        XCTAssertEqual(s.phase, .roundComplete)
        XCTAssertEqual(s.submit("late").points, 0, "answers are refused between rounds")
        s.nextRound()
        XCTAssertEqual(s.phase, .answering)
        XCTAssertEqual(s.scores["u"], 1)
    }

    func testMajorityMatchupBluffAndWager() {
        var w = GameSession(kind: .wouldYouRather, players: players, rounds: 1, seed: 1)
        let opts = w.currentPrompt!.options
        w.submit(opts[0]); w.submit(opts[0]); w.submit(opts[1])
        XCTAssertEqual(w.scores["u"], 1); XCTAssertEqual(w.scores["a"], 1); XCTAssertEqual(w.scores["b"], 0)

        XCTAssertTrue(GameContent.beats("Flight", "Invisibility"))
        XCTAssertFalse(GameContent.beats("Invisibility", "Flight"))
        var m = GameSession(kind: .superpowerShowdown, players: Array(players.prefix(2)), rounds: 1, seed: 1)
        m.submit("Flight"); m.submit("Invisibility")
        XCTAssertEqual(m.scores["u"], 2); XCTAssertEqual(m.scores["a"], 0)

        var b = GameSession(kind: .truthOrBluff, players: [players[0]], rounds: 1, seed: 9)
        let truth = b.currentPrompt!.answers[0]
        XCTAssertEqual(b.submit(truth == "true" ? "True" : "Bluff").points, 1)

        var f = GameSession(kind: .finalQuestion, players: [players[0]], rounds: 1, seed: 1)
        f.scores["u"] = 5
        XCTAssertEqual(f.submit("no idea", wager: 100).points, -5, "wager is capped at the current score")
    }

    func testCountChainSurveyAndWrongAnswers() {
        var c = GameSession(kind: .fiveSecondChallenge, players: [players[0]], rounds: 1, seed: 2)
        let a = c.currentPrompt!.answers
        XCTAssertEqual(c.submit("\(a[0]), \(a[2]) and \(a[4])").points, 2)

        var st = GameSession(kind: .storyChain, players: [players[0]], rounds: 1, seed: 2)
        let word = st.currentPrompt!.extra[0]
        XCTAssertEqual(st.submit("Then the \(word) started glowing brightly.").points, 2)

        var sv = GameSession(kind: .surveyShowdown, players: [players[0]], rounds: 1, seed: 2)
        let top = sv.currentPrompt!
        XCTAssertEqual(sv.submit(top.answers[0]).points, top.points[0])

        var wr = GameSession(kind: .wrongAnswersOnly, players: [players[0]], rounds: 1, seed: 2)
        XCTAssertEqual(wr.submit(wr.currentPrompt!.answers[0]).points, 0, "the real answer scores zero")
    }

    func testWhisperChallengeScoresBySimilarity() {
        var s = GameSession(kind: .whisperChallenge, players: Array(players.prefix(2)), rounds: 1, seed: 5)
        let phrase = s.currentPrompt!.answers[0]
        s.submit(phrase); s.submit(phrase)
        XCTAssertEqual(s.scores["u"], 3)
    }

    func testTalkShowSlateAndPlanner() {
        XCTAssertEqual(ShowSlate.shows.count, 12)
        XCTAssertEqual(ShowSlate.show("S01")?.title, "Late Night with Zachary")
        let show = ShowSlate.show("S05")!
        XCTAssertTrue(show.isSimulation)
        let cast = [CastMember(name: "Zachary", role: .host, voiceID: "system")] +
            show.guests.map { CastMember(id: $0.id, name: $0.name, role: .guest, voiceID: "system", isSimulation: $0.isSimulation) }
        var memory = EpisodeMemory(showID: show.id)
        memory.record(.init(season: 1, episode: 1, topic: "summer movies", guests: ["Rex Hammer"]))
        memory.record(.init(season: 1, episode: 2, topic: "award shows", guests: ["Rex Hammer"]))
        XCTAssertEqual(memory.nextEpisode(season: 1), 3)
        XCTAssertEqual(memory.recurringGuests, ["Rex Hammer"])
        let doc = TalkShowPlanner.plan(show, topic: "game night snacks", cast: cast, season: 1, episode: 3, memory: memory)
        XCTAssertTrue(doc.isSimulation)
        XCTAssertNotNil(doc.disclosure)
        XCTAssertEqual(doc.segments.first?.musicCue, .openingTheme)
        XCTAssertEqual(doc.segments.last?.musicCue, .closingTheme)
        XCTAssertTrue(doc.segments.contains { $0.effect == .applause })
        XCTAssertTrue(doc.segments.contains { $0.text.contains("Final scores") }, "the game segment is played, not scripted")
        for s in doc.segments where s.kind == .dialogue { XCTAssertNotNil(doc.member(s.speakerID)) }
        let planned = doc.segments.map(\.plannedSeconds).reduce(0, +)
        XCTAssertGreaterThan(planned, 0.6 * show.runtimeMinutes * 60)
    }
}

final class StoryWorldTests: XCTestCase {
    func testSixCollectionsWithChapteredStarters() {
        XCTAssertEqual(StoryWorld.collections.count, 6)
        for c in StoryWorld.collections where !c.isInteractive {
            let chapters = ManuscriptParser.chapters(in: c.starter.manuscript)
            XCTAssertEqual(chapters.count, c.starter.chapters.count, c.title)
        }
    }

    func testInteractiveStoryIsAValidGraph() {
        let story = InteractiveStory.midnightHotel
        XCTAssertTrue(story.isValid)
        XCTAssertGreaterThanOrEqual(story.endings.count, 3)
        var s = InteractiveSession(story)
        XCTAssertFalse(s.choose(9))
        XCTAssertTrue(s.choose(1))   // stairs
        XCTAssertTrue(s.choose(0))   // closet
        XCTAssertTrue(s.choose(0))   // help the ghost
        XCTAssertTrue(s.node!.isEnding)
        XCTAssertEqual(s.path, ["start", "stairs", "closet", "helpGhost"])
        s.restart()
        XCTAssertEqual(s.current, "start")
    }
}
