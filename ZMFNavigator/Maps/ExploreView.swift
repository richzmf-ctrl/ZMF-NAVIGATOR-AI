import SwiftUI
import MapKit
import SwiftData
import ZMFCore

struct ExploreView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedPlace.createdAt, order: .reverse) private var places: [SavedPlace]

    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var results: [MKMapItem] = []
    @State private var selected: MKMapItem?
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var showSuggestions = false
    @State private var threeD = false
    @FocusState private var searchFocused: Bool

    private var nav: NavigationSession { app.navigation }

    var body: some View {
        ZStack(alignment: .top) {
            map
            if nav.isGuiding || nav.state == .arrived {
                NavigationHUD()
            } else {
                VStack(spacing: 10) {
                    searchBar
                    if showSuggestions && !app.search.suggestions.isEmpty { suggestionList }
                    if !showSuggestions && nav.state != .routePreview && selected == nil { quickChips }
                    Spacer()
                    if nav.state == .routePreview || nav.state == .searching || nav.state == .offline || nav.errorMessage != nil, selected != nil || nav.destination != nil {
                        RoutePreviewPanel(onClose: closePreview, onStart: startGuidance)
                    } else if let item = selected {
                        placeCard(item)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }
        }
        .onChange(of: nav.isGuiding) { _, guiding in
            withAnimation(ZMFTheme.spring) {
                camera = guiding ? .userLocation(followsHeading: true, fallback: .automatic) : .userLocation(fallback: .automatic)
            }
        }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera, selection: $selected) {
            UserAnnotation()
            if let route = nav.activeRoute {
                MapPolyline(route.polyline).stroke(ZMFTheme.electric, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            } else {
                ForEach(Array(nav.routes.enumerated()), id: \.offset) { index, route in
                    MapPolyline(route.polyline)
                        .stroke(index == nav.selectedRouteIndex ? ZMFTheme.electric : Color.gray.opacity(0.7),
                                style: StrokeStyle(lineWidth: index == nav.selectedRouteIndex ? 8 : 5, lineCap: .round))
                }
            }
            ForEach(results, id: \.self) { item in
                Marker(item: item).tint(ZMFTheme.electric).tag(item)
            }
            if let dest = nav.destination, results.isEmpty {
                Marker(item: dest).tint(ZMFTheme.electric)
            }
        }
        .mapStyle(threeD ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic, pointsOfInterest: .all))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapPitchToggle()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { ctx in
            visibleRegion = ctx.region
            app.search.setRegion(ctx.region)
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Search

    private var searchBar: some View {
        @Bindable var search = app.search
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(ZMFTheme.electric)
            TextField("Search places, addresses or lat, lon", text: $search.query)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { runSearch(search.query) }
                .onChange(of: search.query) { _, q in showSuggestions = !q.isEmpty && searchFocused }
            if app.search.isSearching { ProgressView().controlSize(.small) }
            if !search.query.isEmpty {
                Button { search.query = ""; results = []; showSuggestions = false } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            }
            Button { threeD.toggle() } label: { Image(systemName: threeD ? "view.3d" : "map") }
                .accessibilityLabel("Toggle satellite 3D")
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ZMFTheme.stroke))
    }

    private var suggestionList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(app.search.suggestions, id: \.self) { s in
                    Button {
                        showSuggestions = false
                        searchFocused = false
                        Task {
                            results = await app.search.resolve(s)
                            focus(on: results)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.subheadline.weight(.semibold))
                            Text(s.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10).padding(.horizontal, 14)
                    }
                    Divider().opacity(0.3)
                }
            }
        }
        .frame(maxHeight: 300)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var quickChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(places.filter { $0.kind != "recent" }.prefix(6)) { p in
                    chip(p.kind == "home" ? "house.fill" : p.kind == "work" ? "briefcase.fill" : "star.fill", p.name) { go(to: p) }
                }
                ForEach(places.filter { $0.kind == "recent" }.prefix(4)) { p in
                    chip("clock.arrow.circlepath", p.name) { go(to: p) }
                }
                chip("leaf.fill", "Parks") { discover(.park) }
                chip("beach.umbrella.fill", "Beaches") { discover(.beach) }
                chip("building.columns.fill", "Museums") { discover(.museum) }
                chip("fuelpump.fill", "Gas") { discover(.gasStation) }
                chip("bolt.car.fill", "EV charging") { discover(.evCharger) }
                chip("toilet.fill", "Restrooms") { discover(.restroom) }
                chip("cup.and.saucer.fill", "Coffee") { discover(.cafe) }
            }
        }
    }

    private func chip(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .foregroundStyle(.white)
    }

    private func placeCard(_ item: MKMapItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text(item.name ?? "Selected place").font(.headline)
                    Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button { selected = nil } label: { Image(systemName: "xmark.circle.fill").font(.title2) }.foregroundStyle(.secondary)
            }
            Picker("Mode", selection: Bindable(nav).transport) {
                ForEach(TransportChoice.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Button { Task { await nav.planRoutes(to: item) } } label: { Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            HStack(spacing: 8) {
                saveButton("Set as Home", "house", item, "home")
                saveButton("Set as Work", "briefcase", item, "work")
                saveButton("Favorite", "star", item, "favorite")
            }
        }
        .foregroundStyle(.white)
        .glassPanel()
    }

    private func saveButton(_ title: String, _ symbol: String, _ item: MKMapItem, _ kind: String) -> some View {
        Button {
            if kind != "favorite" { for p in places where p.kind == kind { context.delete(p) } }
            let c = item.placemark.coordinate
            context.insert(SavedPlace(name: item.name ?? title, subtitle: item.placemark.title ?? "", latitude: c.latitude, longitude: c.longitude, kind: kind))
            try? context.save()
        } label: {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: Actions

    private func runSearch(_ text: String) {
        showSuggestions = false
        searchFocused = false
        guard !text.isEmpty else { return }
        Task {
            results = await app.search.search(text, near: visibleRegion)
            focus(on: results)
        }
    }

    private func discover(_ category: MKPointOfInterestCategory) {
        let region = visibleRegion ?? app.location.location.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 8000, longitudinalMeters: 8000) }
        guard let region else { return }
        Task {
            results = await app.search.nearby(category, region: region)
            focus(on: results)
        }
    }

    private func focus(on items: [MKMapItem]) {
        if items.count == 1 { selected = items[0] }
        let coords = items.map { $0.placemark.coordinate }
        guard !coords.isEmpty else { return }
        let lats = coords.map(\.latitude), lons = coords.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.01, (lats.max()! - lats.min()!) * 1.4), longitudeDelta: max(0.01, (lons.max()! - lons.min()!) * 1.4))
        withAnimation(ZMFTheme.spring) { camera = .region(MKCoordinateRegion(center: center, span: span)) }
    }

    private func go(to p: SavedPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)))
        item.name = p.name
        selected = item
        results = [item]
        Task { await nav.planRoutes(to: item) }
    }

    private func closePreview() {
        nav.cancelPreview()
        selected = nil
        results = []
    }

    private func startGuidance() {
        if let d = nav.destination { app.rememberRecent(d) }
        nav.start()
        results = []
        selected = nil
    }
}

struct RoutePreviewPanel: View {
    @Environment(AppModel.self) private var app
    var onClose: () -> Void
    var onStart: () -> Void

    var body: some View {
        let nav = app.navigation
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text(nav.destination?.name ?? "Destination").font(.headline)
                    Text(nav.state.displayName).font(.caption).foregroundStyle(ZMFTheme.electric)
                }
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2) }.foregroundStyle(.secondary)
            }
            Picker("Mode", selection: Bindable(nav).transport) {
                ForEach(TransportChoice.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: nav.transport) { _, _ in
                if let d = nav.destination { Task { await nav.planRoutes(to: d) } }
            }
            if nav.state == .searching { ProgressView("Calculating routes…").tint(ZMFTheme.electric) }
            if let msg = nav.errorMessage { NoticeBanner(symbol: "exclamationmark.triangle.fill", text: msg) }
            if let eta = nav.transitETA {
                Text("Transit ETA: \(Duration.seconds(eta.expectedTravelTime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))")
                    .font(.subheadline)
            }
            ForEach(Array(nav.routes.enumerated()), id: \.offset) { i, r in
                Button { nav.selectedRouteIndex = i } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Duration.seconds(r.expectedTravelTime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                                .font(.title3.weight(.bold))
                            Text("\(Measurement(value: r.distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))) · \(r.name)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if !r.advisoryNotices.isEmpty { Text(r.advisoryNotices.joined(separator: " · ")).font(.caption2).foregroundStyle(ZMFTheme.warning).lineLimit(2) }
                        }
                        Spacer()
                        if i == nav.selectedRouteIndex { Image(systemName: "checkmark.circle.fill").foregroundStyle(ZMFTheme.electric) }
                    }
                    .padding(10)
                    .background(Color.white.opacity(i == nav.selectedRouteIndex ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            HStack(spacing: 10) {
                if nav.state == .routePreview {
                    Button(action: onStart) { Label("Go", systemImage: "location.north.line.fill") }.buttonStyle(PrimaryButtonStyle())
                }
                Button { nav.openInAppleMaps() } label: {
                    Label("Apple Maps", systemImage: "map").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            HStack(spacing: 14) {
                Toggle("Avoid tolls", isOn: Bindable(app.settings).avoidTolls)
                Toggle("Avoid highways", isOn: Bindable(app.settings).avoidHighways)
            }
            .font(.caption)
            .toggleStyle(.button)
        }
        .foregroundStyle(.white)
        .glassPanel()
    }
}

/// Minimal, glanceable driving UI: next maneuver, ETA, remaining distance, GPS state.
struct NavigationHUD: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let nav = app.navigation
        let units = app.settings.units
        VStack(spacing: 10) {
            if let step = nav.currentStep {
                HStack(spacing: 14) {
                    Image(systemName: symbol(step.maneuver)).font(.system(size: 44, weight: .bold)).frame(width: 60)
                    VStack(alignment: .leading, spacing: 4) {
                        if let p = nav.progress {
                            Text(SpokenDistance.format(meters: p.distanceToNextManeuver, units: units)).font(.title.weight(.heavy))
                        }
                        Text(step.instruction).font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    }
                    Spacer()
                }
                .padding(16)
                .background(ZMFTheme.electric.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .foregroundStyle(.black)
            }
            if nav.state != .navigating {
                NoticeBanner(symbol: nav.state == .arrived ? "flag.checkered" : "exclamationmark.triangle.fill",
                             text: statusText(nav), color: nav.state == .arrived ? ZMFTheme.success : ZMFTheme.warning)
            }
            Spacer()
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    if let arrival = nav.arrivalDate {
                        Text(arrival, style: .time).font(.title2.weight(.bold))
                        Text("arrival").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let p = nav.progress {
                    VStack(spacing: 2) {
                        Text(Duration.seconds(p.timeRemaining).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).font(.title3.weight(.bold))
                        Text(SpokenDistance.format(meters: p.distanceRemaining, units: units)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    gps(p.gpsQuality)
                }
                Button { app.navigation.end() } label: {
                    Text(nav.state == .arrived ? "Done" : "End").font(.headline).frame(width: 90, height: 56)
                        .background(ZMFTheme.danger, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("End navigation")
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            if let p = nav.progress {
                ProgressView(value: p.fractionComplete).tint(ZMFTheme.electric).padding(.horizontal, 6)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
    }

    private func statusText(_ nav: NavigationSession) -> String {
        switch nav.state {
        case .offRoute: return "Off route"
        case .recalculating: return "Recalculating…"
        case .gpsUnavailable: return "GPS signal lost — guidance resumes when it returns."
        case .offline: return nav.errorMessage ?? "Offline — following the last calculated route."
        case .arrived: return app.settings.customPhrases.arrival
        default: return nav.state.displayName
        }
    }

    private func gps(_ q: GPSQuality) -> some View {
        let color: Color = q == .excellent || q == .good ? ZMFTheme.success : (q == .fair ? ZMFTheme.warning : ZMFTheme.danger)
        return VStack(spacing: 2) {
            Image(systemName: "location.fill.viewfinder").foregroundStyle(color)
            Text("GPS \(q.rawValue)").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.trailing, 10)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ m: ManeuverKind) -> String {
        switch m {
        case .left, .sharpLeft: return "arrow.turn.up.left"
        case .right, .sharpRight: return "arrow.turn.up.right"
        case .slightLeft, .rampLeft: return "arrow.up.left"
        case .slightRight, .rampRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .merge: return "arrow.merge"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .ferry: return "ferry.fill"
        case .arrive: return "flag.checkered"
        case .depart, .straight, .other: return "arrow.up"
        }
    }
}
