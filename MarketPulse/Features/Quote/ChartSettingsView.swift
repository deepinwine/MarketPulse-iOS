import SwiftUI

/// Edits a copy of the chart preferences; 完成 saves it for every chart.
struct ChartSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ChartPreferences

    init(chart: ChartPreferences) {
        _draft = State(initialValue: chart)
    }

    private var duplicatePeriod: Bool {
        Set(draft.movingAverages.map(\.period)).count != draft.movingAverages.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("主图") {
                    Picker("主图指标", selection: $draft.mode) {
                        Text("裸 K").tag(OverlayMode.bare)
                        Text("MA").tag(OverlayMode.ma)
                        Text("看盘系统").tag(OverlayMode.monitor)
                        Text("MA + 看盘").tag(OverlayMode.both)
                    }
                    .pickerStyle(.segmented)
                    Toggle("TD9", isOn: $draft.showTd9)
                    Toggle("TD13", isOn: $draft.showTd13)
                    Picker("阳线样式", selection: $draft.bullishStyle) {
                        Text("实心阳线").tag(BullishStyle.solid)
                        Text("空心阳线").tag(BullishStyle.hollow)
                    }
                }
                if draft.maEnabled {
                    Section {
                        ForEach($draft.movingAverages) { $line in
                            HStack(spacing: 12) {
                                Menu {
                                    ForEach(ChartPreferences.palette, id: \.self) { hex in
                                        Button {
                                            line.color = hex
                                        } label: {
                                            Label(hex, image: "circle.fill")
                                        }
                                    }
                                } label: {
                                    Circle()
                                        .fill(Color(hex: line.color))
                                        .frame(width: 22, height: 22)
                                }
                                .accessibilityLabel("均线颜色")
                                Text("MA")
                                TextField("周期", value: $line.period, format: .number)
                                    .keyboardType(.numberPad)
                                    .frame(width: 64)
                                Spacer()
                                Stepper(value: $line.width, in: 1...5) {
                                    Text("线宽 \(line.width)")
                                        .monospacedDigit()
                                }
                                .fixedSize()
                            }
                        }
                        .onDelete { draft.movingAverages.remove(atOffsets: $0) }
                        Button("添加均线") {
                            let period = (draft.movingAverages.map(\.period).max() ?? 0) + 20
                            let color = ChartPreferences.palette[draft.movingAverages.count % ChartPreferences.palette.count]
                            draft.movingAverages.append(MALine(period: period, color: color, width: 1))
                        }
                        .disabled(draft.movingAverages.count >= 32)
                    } header: {
                        Text("均线")
                    } footer: {
                        if draft.movingAverages.isEmpty {
                            Text("至少保留一条均线").foregroundStyle(.rising)
                        } else if duplicatePeriod {
                            Text("均线周期不能重复").foregroundStyle(.rising)
                        }
                    }
                }
                Section("副图") {
                    Picker("副图 1", selection: $draft.slots[0]) {
                        ForEach(ChartSlot.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Picker("副图 2", selection: $draft.slots[1]) {
                        ForEach(ChartSlot.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
                Section("高度") {
                    Stepper(value: $draft.priceHeight, in: 180...600, step: 20) {
                        LabeledContent("主图", value: "\(draft.priceHeight)")
                    }
                    Stepper(value: $draft.panelHeight, in: 64...400, step: 10) {
                        LabeledContent("副图", value: "\(draft.panelHeight)")
                    }
                }
                Section("默认周期") {
                    Picker("打开个股页时", selection: $draft.defaultPeriod) {
                        ForEach(model.periods, id: \.self) { Text(Format.periodName($0)).tag($0) }
                    }
                }
            }
            .navigationTitle("图表设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        model.chart = draft
                        dismiss()
                    }
                    .disabled(draft.movingAverages.isEmpty || duplicatePeriod)
                }
            }
        }
    }
}
