//
//  FlickCalibrationView.swift
//  MainApp
//
//  「へんなキーボード」マイルストーン1: フリック位置合わせ画面。
//  キーを表示せず、ユーザーが「あると思う場所」を空白エリアで操作してもらい、
//  その感覚を記録して個人向けレイアウト生成に使う。
//

import AzooKeyUtils
import SwiftUI

struct FlickCalibrationView: View {
    @EnvironmentObject private var keyboardConfiguration: KeyboardConfigurationState
    @State private var manager: CustardManager?
    @State private var currentIndex = 0
    @State private var records: [FlickCalibrationRecord] = []
    @State private var finished = false
    @State private var statusMessage: String?

    private var steps: [FlickCalibrationStep] {
        FlickCalibrationSteps.all
    }

    private var currentStep: FlickCalibrationStep? {
        steps.indices.contains(currentIndex) ? steps[currentIndex] : nil
    }

    var body: some View {
        Form {
            Section(header: Text("キーの位置合わせ")) {
                Text("キーは表示されません。あると思う場所で操作してください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if finished {
                completionSection
            } else if let step = currentStep {
                measurementSection(step: step)
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                }
            }
        }
        .navigationBarTitle(Text("キーの位置合わせ"), displayMode: .inline)
        .onAppear {
            manager = keyboardConfiguration.custardManager
        }
    }

    // MARK: - 計測中

    private func measurementSection(step: FlickCalibrationStep) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(min(currentIndex + 1, steps.count)) / \(steps.count)")
                        .font(.headline)
                    Spacer()
                }
                ProgressView(value: Double(records.count), total: Double(steps.count))

                Text(step.target)
                    .font(.system(size: 64, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)

                Text(instructionText(for: step))
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .center)

                touchArea
            }
            .padding(.vertical, 4)

            HStack {
                Button("ひとつ戻る") {
                    goBack()
                }
                .disabled(records.isEmpty)
                Spacer()
                Button("キャンセル", role: .destructive) {
                    resetFlow()
                }
            }
        }
    }

    private var touchArea: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.15))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.secondary.opacity(0.4))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onEnded { value in
                            recordGesture(value: value, size: geometry.size)
                        }
                )
        }
        .frame(minHeight: 260)
    }

    private func instructionText(for step: FlickCalibrationStep) -> String {
        switch step.direction {
        case .tap:
            return "下の空白で「\(step.target)」をタップ"
        default:
            return "下の空白で「\(centerTarget(for: step))」の位置から\(step.direction.instructionLabel)"
        }
    }

    /// フリック指示のために、そのキーの中心（タップ）の文字を引く。
    private func centerTarget(for step: FlickCalibrationStep) -> String {
        steps.first { $0.keyID == step.keyID && $0.direction == .tap }?.target ?? step.target
    }

    private func recordGesture(value: DragGesture.Value, size: CGSize) {
        guard let step = currentStep, size.width > 0, size.height > 0 else {
            return
        }
        let record = FlickCalibrationRecord(
            stepID: step.id,
            keyID: step.keyID,
            target: step.target,
            direction: step.direction,
            startX: clamp01(Double(value.startLocation.x / size.width)),
            startY: clamp01(Double(value.startLocation.y / size.height)),
            endX: clamp01(Double(value.location.x / size.width)),
            endY: clamp01(Double(value.location.y / size.height))
        )
        records.append(record)
        statusMessage = nil
        if records.count >= steps.count {
            finished = true
            saveProfile()
        } else {
            currentIndex += 1
        }
    }

    private func goBack() {
        guard !records.isEmpty else {
            return
        }
        records.removeLast()
        finished = false
        // 計測中は currentIndex == records.count が不変条件。取り消したステップをやり直す位置に戻る。
        currentIndex = records.count
        statusMessage = nil
    }

    private func resetFlow() {
        records = []
        currentIndex = 0
        finished = false
        statusMessage = nil
    }

    // MARK: - 完了後

    private var completionSection: some View {
        Section(header: Text("計測が終わりました")) {
            Text("52回分の操作を記録しました。この配置をキーボードに反映するか、標準に戻すか選べます。")
            Button("この配置をキーボードに反映") {
                applyCustard()
            }
            .foregroundStyle(.accentColor)
            Button("標準に戻す", role: .destructive) {
                restoreStandard()
            }
            Button("もう一度測る") {
                resetFlow()
            }
        }
    }

    private func saveProfile() {
        let profile = FlickCalibrationProfile(version: 1, createdAt: Date(), records: records)
        do {
            try FlickCalibrationProfile.save(profile)
        } catch {
            statusMessage = "記録の保存に失敗しました: \(error.localizedDescription)"
        }
    }

    private func applyCustard() {
        let profile = FlickCalibrationProfile(version: 1, createdAt: Date(), records: records)
        let custard = PersonalFlickCustardBuilder.makeCustard(profile: profile)
        var manager = self.manager ?? keyboardConfiguration.custardManager
        do {
            try manager.saveCustard(custard: custard, metadata: .init(origin: .userMade), updateTabBar: true)
            self.manager = manager
            keyboardConfiguration.custardManager = manager
            statusMessage = "「へんなフリック」をキーボードに反映しました。タブバーから切り替えて使えます。"
        } catch {
            statusMessage = "反映に失敗しました: \(error.localizedDescription)"
        }
    }

    private func restoreStandard() {
        var manager = self.manager ?? keyboardConfiguration.custardManager
        manager.removeCustard(identifier: PersonalFlickCustardBuilder.custardIdentifier)
        self.manager = manager
        keyboardConfiguration.custardManager = manager
        FlickCalibrationProfile.delete()
        statusMessage = "標準のレイアウトに戻しました。"
    }

    private func clamp01(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
