import SwiftUI
import ZMFCore

struct TravelView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var showVehicle = false
    @State private var estimateTarget: TravelOption?

    var body: some View {
        @Bindable var t = app.travel
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    modePicker
                    VStack(spacing: 12) {
                        field("From", text: $t.origin, symbol: "location.circle")
                        field("To", text: $t.destination, symbol: "mappin.circle")
                        DatePicker("Depart", selection: $t.departure, displayedComponents: [.date, .hourAndMinute])
                        Toggle("Return trip", isOn: $t.hasReturn)
                        if t.hasReturn { DatePicker("Return", selection: $t.returnDate, in: t.departure..., displayedComponents: .date) }
                        Stepper("Travelers: \(t.travelers)", value: $t.travelers, in: 1...20)
                        Stepper("Checked bags each: \(t.checkedBags)", value: $t.checkedBags, in: 0...4)
                        HStack {
                            field("Max budget $", text: $t.budgetText, symbol: "dollarsign").keyboardType(.decimalPad)
                            field("Max hours", text: $t.maxHoursText, symbol: "clock").keyboardType(.decimalPad)
                        }
                        Toggle("Flexible dates", isOn: $t.flexibleDates)
                        Toggle("Accessibility requirements", isOn: $t.accessibility)
                    }
                    .foregroundStyle(.white)
                    .glassPanel()

                    costInputs

                    Button {
                        Task { await t.search() }
                    } label: {
                        if t.isSearching { ProgressView().tint(.black) } else { Label("Compare options", systemImage: "arrow.left.arrow.right") }
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    if let m = t.message { NoticeBanner(symbol: "info.circle.fill", text: m) }
                    if !t.ranked.isEmpty || !t.options.isEmpty { results }
                    NoticeBanner(symbol: "checkmark.shield.fill",
                                 text: "ZMF never invents fares, departures or seat availability. Prices are labeled by source. Nothing is purchased in the app — booking happens on the provider's own site after you confirm.",
                                 color: ZMFTheme.electric)
                }
                .padding()
            }
            .navigationTitle("ZMF Travel")
            .zmfScreen()
            .sheet(isPresented: $showVehicle) { VehicleEditor() }
            .sheet(item: $estimateTarget) { o in EstimateEditor(option: o) }
        }
    }

    private var modePicker: some View {
        @Bindable var t = app.travel
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(TravelSearchMode.allCases) { m in
                    Button { t.mode = m } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: m.symbol).font(.title2)
                            Text(m.code).font(.caption2.weight(.bold)).opacity(0.7)
                            Text(m.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .frame(width: 130, height: 110, alignment: .topLeading)
                        .padding(12)
                        .background(t.mode == m ? ZMFTheme.electric.opacity(0.3) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(t.mode == m ? ZMFTheme.electric : ZMFTheme.stroke))
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }

    private var costInputs: some View {
        @Bindable var t = app.travel
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "True cost inputs", subtitle: "Every assumption is editable", symbol: "function")
                Button("Vehicle") { showVehicle = true }
            }
            Text("\(app.settings.vehicle.name) · \(app.settings.vehicle.powerTrain == .electric ? String(format: "%.1f mi/kWh @ $%.2f", app.settings.vehicle.milesPerKWh, app.settings.vehicle.electricityPricePerKWh) : String(format: "%.0f mpg @ $%.2f/gal", app.settings.vehicle.milesPerGallon, app.settings.vehicle.fuelPricePerGallon))")
                .font(.caption).foregroundStyle(.secondary)
            money("Tolls (each way)", $t.tolls)
            money("Parking", $t.parking)
            Stepper("Nights: \(t.nights)", value: $t.nights, in: 0...60)
            if t.nights > 0 { money("Lodging per night", $t.lodgingPerNight) }
            money("Food per person per day", $t.foodPerDay)
            Toggle("Include vehicle wear", isOn: $t.includeWear)
        }
        .foregroundStyle(.white)
        .glassPanel()
    }

    private var results: some View {
        let t = app.travel
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: t.mode.title, subtitle: t.mode.summary, symbol: t.mode.symbol)
            ForEach(t.ranked) { o in optionRow(o) }
            let hidden = t.options.filter { o in !t.ranked.contains { $0.id == o.id } }
            if !hidden.isEmpty {
                Text("Filtered out by this mode").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(hidden) { o in optionRow(o).opacity(0.5) }
            }
            if let b = t.drivingBreakdown {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Driving cost breakdown").font(.headline)
                    ForEach(b.lines) { line in
                        HStack { Text(line.label); Spacer(); Text(line.amount, format: .currency(code: "USD")) }.font(.subheadline)
                    }
                    Divider()
                    HStack { Text("Total (\(b.legs == 2 ? "round trip" : "one way"))").bold(); Spacer(); Text(b.total, format: .currency(code: "USD")).bold() }
                    HStack { Text("Per traveler (\(b.travelers))"); Spacer(); Text(b.perTraveler, format: .currency(code: "USD")) }.font(.subheadline)
                    Text("Calculated estimate from your vehicle profile and inputs — not a quote.").font(.caption2).foregroundStyle(.secondary)
                }
                .glassPanel()
            }
        }
        .foregroundStyle(.white)
    }

    private func optionRow(_ o: TravelOption) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(o.kind.displayName).font(.caption.weight(.bold)).foregroundStyle(ZMFTheme.electric)
                Spacer()
                StatusPill(text: o.fareStatus.label, color: o.fareStatus.hasPrice ? ZMFTheme.success : ZMFTheme.warning)
            }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.provider).font(.headline)
                    Text(o.summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let price = o.totalPrice { Text(price, format: .currency(code: "USD")).font(.title3.weight(.bold)) }
                    else { Text("—").font(.title3.weight(.bold)) }
                    if let m = o.durationMinutes { Text("\(m / 60)h \(m % 60)m").font(.caption).foregroundStyle(.secondary) }
                }
            }
            HStack {
                if let url = o.bookingURL {
                    Button { openURL(url) } label: { Label("Open provider", systemImage: "arrow.up.right.square") }
                        .font(.caption.weight(.semibold))
                }
                Spacer()
                if o.fareStatus == .unavailable || o.fareStatus == .userEstimate {
                    Button("Enter my estimate") { estimateTarget = o }.font(.caption)
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    private func field(_ title: String, text: Binding<String>, symbol: String) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(ZMFTheme.electric)
            TextField(title, text: text).autocorrectionDisabled()
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func money(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
        }
    }
}

struct EstimateEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let option: TravelOption
    @State private var value: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Total price for all travelers", value: $value, format: .currency(code: "USD")).keyboardType(.decimalPad)
                } footer: {
                    Text("Shown as “User-entered estimate”, never as a live fare.")
                }
            }
            .navigationTitle(option.provider)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { app.travel.setEstimate(value, for: option.provider); dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear") { app.travel.setEstimate(nil, for: option.provider); dismiss() }
                }
            }
        }
        .onAppear { value = option.totalPrice }
    }
}

struct VehicleEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var s = app.settings
        NavigationStack {
            Form {
                Section("Presets") {
                    ForEach(VehicleProfile.presets) { p in
                        Button(p.name) { s.vehicle = p }
                    }
                }
                Section("Vehicle") {
                    TextField("Name", text: $s.vehicle.name)
                    Picker("Power train", selection: $s.vehicle.powerTrain) {
                        ForEach(PowerTrain.allCases) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    if s.vehicle.powerTrain == .electric {
                        number("Miles per kWh", $s.vehicle.milesPerKWh)
                        number("Electricity $/kWh", $s.vehicle.electricityPricePerKWh)
                    } else {
                        number("Miles per gallon", $s.vehicle.milesPerGallon)
                        number("Fuel $/gallon", $s.vehicle.fuelPricePerGallon)
                    }
                    number("Wear $/mile", $s.vehicle.wearCostPerMile)
                }
                Section { Text("Prices here are your assumptions, not live fuel prices.").font(.footnote) }
            }
            .navigationTitle("Vehicle profile")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func number(_ title: String, _ v: Binding<Double>) -> some View {
        HStack { Text(title); Spacer(); TextField(title, value: v, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100) }
    }
}
