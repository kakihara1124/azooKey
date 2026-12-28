//
//  PersonalFlickCustardBuilder.swift
//  AzooKeyUtils
//
//  「へんなキーボード」マイルストーン1: 位置合わせの記録から、
//  ユーザーの感覚に寄せたフリックレイアウト（Custard）を生成する。
//

import CustardKit
import Foundation

public enum PersonalFlickCustardBuilder {
    public static let custardIdentifier = "henna_personal_flick"

    // MARK: - アルゴリズム
    //
    // グリッドは Custard.flickJapanese と同じ5列×4行。
    // 記録の開始位置（正規化座標0...1）をグリッド座標へ変換する:
    //   gx = startX * 5, gy = startY * 4
    //
    // キーごとに次を行う。
    // 1. 中心の推定: 各記録について「グリッド点 − 方向オフセット (direction.gridOffset)」
    //    が、そのユーザーが思うキー中心の推定値になる。これらの平均を個人中心とする。
    // 2. ずれ (shift): 個人中心 − 公称中心 を各軸 −0.35...0.35 にクランプする。
    //    記録が無いキーは標準の指定子のままにする。
    // 3. 大きさ (scale): 生のグリッド点の、個人中心まわりの平均絶対偏差 (MAD) を、
    //    公称オフセットから計算した想定MADで割った比を、各軸 0.9...1.1 にクランプする。
    //    想定MADが0、または記録が2件未満の場合は scale = 1 とする。
    //    （ばらつきが大きい人ほどキーを少し大きく、正確な人ほど少し小さくする意図。）
    // 4. 新しい指定子: width = 公称width × scaleX, height = 公称height × scaleY,
    //    x = 公称中心X + shiftX − width/2, y も同様。

    private static let columnCount: Double = 5
    private static let rowCount: Double = 4
    private static let maxShift: Double = 0.35
    private static let minScale: Double = 0.9
    private static let maxScale: Double = 1.1

    public static func makeCustard(profile: FlickCalibrationProfile) -> Custard {
        let stock = Custard.flickJapanese

        // キーごとにパーソナライズした指定子を計算する（記録があるキーのみ）
        var personalized: [String: GridFitPositionSpecifier] = [:]
        for layout in FlickCalibrationSteps.nominalLayouts {
            let records = profile.records.filter { $0.keyID == layout.keyID }
            guard !records.isEmpty else {
                continue
            }
            personalized[layout.keyID] = personalizedSpecifier(layout: layout, records: records)
        }

        // 標準レイアウトのキーのうち、公称配置と一致する指定子を持つものを差し替える。
        // それ以外のキー（タブキーなど）はそのまま残す。
        var newKeys: [CustardKeyPositionSpecifier: CustardInterfaceKey] = [:]
        for (specifier, key) in stock.interface.keys {
            if case let .gridFit(gridFit) = specifier,
               let layout = FlickCalibrationSteps.nominalLayouts.first(where: {
                   $0.x == gridFit.x && $0.y == gridFit.y && $0.width == gridFit.width && $0.height == gridFit.height
               }),
               let newSpecifier = personalized[layout.keyID] {
                newKeys[.gridFit(newSpecifier)] = key
            } else {
                newKeys[specifier] = key
            }
        }

        return Custard(
            identifier: custardIdentifier,
            language: stock.language,
            input_style: stock.input_style,
            metadata: .init(custard_version: stock.metadata.custard_version, display_name: "へんなフリック"),
            interface: .init(keyStyle: stock.interface.keyStyle, keyLayout: stock.interface.keyLayout, keys: newKeys)
        )
    }

    private static func personalizedSpecifier(layout: FlickKeyNominalLayout, records: [FlickCalibrationRecord]) -> GridFitPositionSpecifier {
        // 記録の開始位置をグリッド座標へ
        let gridPoints: [(x: Double, y: Double)] = records.map { record in
            (x: record.startX * columnCount, y: record.startY * rowCount)
        }

        // 1. 中心の推定（各記録のグリッド点から方向オフセットを引いたものの平均）
        let estimates: [(x: Double, y: Double)] = records.indices.map { index in
            let offset = records[index].direction.gridOffset
            let point = gridPoints[index]
            return (x: point.x - offset.x, y: point.y - offset.y)
        }
        let personalCenterX = estimates.map { $0.x }.reduce(0, +) / Double(estimates.count)
        let personalCenterY = estimates.map { $0.y }.reduce(0, +) / Double(estimates.count)

        // 2. ずれ（クランプ付き）
        let shiftX = clamp(personalCenterX - layout.centerX, min: -maxShift, max: maxShift)
        let shiftY = clamp(personalCenterY - layout.centerY, min: -maxShift, max: maxShift)

        // 3. 大きさ（MADの比、クランプ付き）
        let scaleX = scale(
            actualPoints: gridPoints.map { $0.x },
            personalCenter: personalCenterX,
            nominalCenter: layout.centerX,
            offsets: records.map { $0.direction.gridOffset.x },
            recordCount: records.count
        )
        let scaleY = scale(
            actualPoints: gridPoints.map { $0.y },
            personalCenter: personalCenterY,
            nominalCenter: layout.centerY,
            offsets: records.map { $0.direction.gridOffset.y },
            recordCount: records.count
        )

        // 4. 新しい指定子
        let width = layout.width * scaleX
        let height = layout.height * scaleY
        return GridFitPositionSpecifier(
            x: layout.centerX + shiftX - width / 2,
            y: layout.centerY + shiftY - height / 2,
            width: width,
            height: height
        )
    }

    /// 実測のばらつきと想定のばらつきの比からスケールを求める。
    private static func scale(actualPoints: [Double], personalCenter: Double, nominalCenter: Double, offsets: [Double], recordCount: Int) -> Double {
        guard recordCount >= 2 else {
            return 1
        }
        let actualMAD = meanAbsoluteDeviation(of: actualPoints, around: personalCenter)
        // 想定側: 公称中心＋オフセット の点群について、その平均まわりのMADを取る
        let expectedPoints = offsets.map { nominalCenter + $0 }
        let expectedTotal: Double = expectedPoints.reduce(0.0, +)
        let expectedCenter = expectedTotal / Double(expectedPoints.count)
        let expectedMAD = meanAbsoluteDeviation(of: expectedPoints, around: expectedCenter)
        guard expectedMAD != 0 else {
            return 1
        }
        return clamp(actualMAD / expectedMAD, min: minScale, max: maxScale)
    }

    private static func meanAbsoluteDeviation(of values: [Double], around center: Double) -> Double {
        guard !values.isEmpty else {
            return 0
        }
        let deviations: [Double] = values.map { Swift.abs($0 - center) }
        let total: Double = deviations.reduce(0.0, +)
        return total / Double(values.count)
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(Swift.max(value, lower), upper)
    }
}
