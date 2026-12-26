//
//  FlickCalibrationProfile.swift
//  AzooKeyUtils
//
//  「へんなキーボード」マイルストーン1: フリック位置合わせのデータ定義。
//  ユーザーが「キーがあると思う場所」を空白エリアで操作した記録を保持し、
//  PersonalFlickCustardBuilder が個人向けレイアウトの生成に使う。
//

import Foundation

/// フリック位置合わせで求める操作の方向。
public enum FlickCalibrationDirection: String, Codable, Sendable, CaseIterable {
    case tap
    case left
    case up
    case right
    case down

    /// 標準レイアウト上で、キーの中心からその方向のバリエーションまでの想定オフセット（グリッド単位）。
    /// フリック先は中心からおおよそ0.3マスずれているものとして扱う。
    public var gridOffset: (x: Double, y: Double) {
        switch self {
        case .tap:
            return (x: 0, y: 0)
        case .left:
            return (x: -0.3, y: 0)
        case .up:
            return (x: 0, y: -0.3)
        case .right:
            return (x: 0.3, y: 0)
        case .down:
            return (x: 0, y: 0.3)
        }
    }

    /// ユーザーへの指示文に使う日本語ラベル。
    public var instructionLabel: String {
        switch self {
        case .tap:
            return "タップ"
        case .left:
            return "左にフリック"
        case .up:
            return "上にフリック"
        case .right:
            return "右にフリック"
        case .down:
            return "下にフリック"
        }
    }
}

/// 位置合わせ1回分の操作記録。
/// 座標は空白タッチエリア内の位置を0...1に正規化したもの。
public struct FlickCalibrationRecord: Codable, Sendable {
    public init(stepID: String, keyID: String, target: String, direction: FlickCalibrationDirection, startX: Double, startY: Double, endX: Double, endY: Double) {
        self.stepID = stepID
        self.keyID = keyID
        self.target = target
        self.direction = direction
        self.startX = startX
        self.startY = startY
        self.endX = endX
        self.endY = endY
    }

    /// 対応する FlickCalibrationStep の id
    public var stepID: String
    /// 対象キーの識別子（例: "a", "ka", "delete"）
    public var keyID: String
    /// 入力してほしい文字・ラベル（例: "あ", "削除"）
    public var target: String
    /// 求めた操作の方向
    public var direction: FlickCalibrationDirection
    /// タッチ開始位置（正規化座標）
    public var startX: Double
    public var startY: Double
    /// タッチ終了位置（正規化座標）
    public var endX: Double
    public var endY: Double
}

/// 位置合わせの全記録。App Groupコンテナの personal_flick/profile.json にJSONで保存する。
public struct FlickCalibrationProfile: Codable, Sendable {
    public init(version: Int = 1, createdAt: Date = Date(), records: [FlickCalibrationRecord] = []) {
        self.version = version
        self.createdAt = createdAt
        self.records = records
    }

    public var version: Int
    public var createdAt: Date
    public var records: [FlickCalibrationRecord]

    public enum StorageError: Error {
        case containerUnavailable
    }

    /// 保存先ディレクトリ（App Groupコンテナ直下の personal_flick/）
    public static var directoryURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedStore.appGroupKey)?
            .appendingPathComponent("personal_flick", isDirectory: true)
    }

    /// 保存先ファイル
    public static var fileURL: URL? {
        directoryURL?.appendingPathComponent("profile.json")
    }

    public static func save(_ profile: FlickCalibrationProfile) throws {
        guard let directoryURL, let fileURL else {
            throw StorageError.containerUnavailable
        }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)
        try data.write(to: fileURL, options: .atomic)
    }

    /// 保存済みプロファイルを読み込む。存在しない・読めない場合は nil。
    public static func load() -> FlickCalibrationProfile? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(FlickCalibrationProfile.self, from: data)
    }

    public static func delete() {
        guard let fileURL else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// 位置合わせの1ステップ（ユーザーへの1回の指示）。
public struct FlickCalibrationStep: Sendable, Identifiable {
    public init(id: String, keyID: String, target: String, direction: FlickCalibrationDirection) {
        self.id = id
        self.keyID = keyID
        self.target = target
        self.direction = direction
    }

    public var id: String
    public var keyID: String
    public var target: String
    public var direction: FlickCalibrationDirection
}

/// 標準フリックレイアウト上でのキーの公称（ノミナル）な配置。
public struct FlickKeyNominalLayout: Sendable {
    public init(keyID: String, x: Double, y: Double, width: Double, height: Double) {
        self.keyID = keyID
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var keyID: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public var centerX: Double {
        x + width / 2
    }

    public var centerY: Double {
        y + height / 2
    }
}

public enum FlickCalibrationSteps {
    /// 位置合わせの全ステップ。
    /// キーごとに（タップ, 左, 上, 右, 下）の順で並ぶ。
    /// 内訳: フリックキー9行×5方向 + わ行4方向（下方向なし） + システムキー3タップ = 52ステップ。
    /// 進捗表示の「01 / 52」はこの総数に対応する。
    public static let all: [FlickCalibrationStep] = {
        // (keyID, [中心, 左, 上, 右, 下]) 。わ行だけ下方向がないため4要素。
        let rows: [(keyID: String, targets: [String])] = [
            ("a", ["あ", "い", "う", "え", "お"]),
            ("ka", ["か", "き", "く", "け", "こ"]),
            ("sa", ["さ", "し", "す", "せ", "そ"]),
            ("ta", ["た", "ち", "つ", "て", "と"]),
            ("na", ["な", "に", "ぬ", "ね", "の"]),
            ("ha", ["は", "ひ", "ふ", "へ", "ほ"]),
            ("ma", ["ま", "み", "む", "め", "も"]),
            ("ya", ["や", "「", "ゆ", "」", "よ"]),
            ("ra", ["ら", "り", "る", "れ", "ろ"]),
            ("wa", ["わ", "を", "ん", "ー"]),
        ]
        let directions: [FlickCalibrationDirection] = [.tap, .left, .up, .right, .down]
        var steps: [FlickCalibrationStep] = []
        for row in rows {
            for (target, direction) in zip(row.targets, directions) {
                steps.append(FlickCalibrationStep(
                    id: "\(row.keyID)_\(direction.rawValue)",
                    keyID: row.keyID,
                    target: target,
                    direction: direction
                ))
            }
        }
        // システムキーはタップのみ
        steps.append(FlickCalibrationStep(id: "delete_tap", keyID: "delete", target: "削除", direction: .tap))
        steps.append(FlickCalibrationStep(id: "space_tap", keyID: "space", target: "空白", direction: .tap))
        steps.append(FlickCalibrationStep(id: "enter_tap", keyID: "enter", target: "決定", direction: .tap))
        return steps
    }()

    /// Custard.flickJapanese のグリッド（5列×4行）における各キーの公称配置。
    /// フリックキー10個（すべて1×1）と、右列のシステムキー3個（決定だけ1×2）。
    public static let nominalLayouts: [FlickKeyNominalLayout] = [
        FlickKeyNominalLayout(keyID: "a", x: 1, y: 0, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ka", x: 2, y: 0, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "sa", x: 3, y: 0, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ta", x: 1, y: 1, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "na", x: 2, y: 1, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ha", x: 3, y: 1, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ma", x: 1, y: 2, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ya", x: 2, y: 2, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "ra", x: 3, y: 2, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "wa", x: 2, y: 3, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "delete", x: 4, y: 0, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "space", x: 4, y: 1, width: 1, height: 1),
        FlickKeyNominalLayout(keyID: "enter", x: 4, y: 2, width: 1, height: 2),
    ]
}
