// LinePlot and AreaPlot of iOS 18: a whole collection as one piece of a chart. Built with -module-abi-name Charts.
// Each data element becomes one native mark with its own style, dimensions and projections.
import Charts
import Foundation
import SwiftUI

public struct PlottableProjection<DataElement, DataValue: Plottable> {
    let value: (DataElement) -> PlottableValue<DataValue>
}
extension PlottableProjection {
    public static func value(_ label: Text, _ value: KeyPath<DataElement, DataValue>) -> PlottableProjection {
        PlottableProjection { .value(label, $0[keyPath: value]) }
    }
    public static func value(_ label: some StringProtocol, _ value: KeyPath<DataElement, DataValue>) -> PlottableProjection {
        PlottableProjection { .value(label, $0[keyPath: value]) }
    }
    public static func value(_ labelKey: LocalizedStringKey, _ value: KeyPath<DataElement, DataValue>) -> PlottableProjection {
        PlottableProjection { .value(labelKey, $0[keyPath: value]) }
    }
}
extension PlottableProjection where DataValue == Date {
    static func date(_ label: Text, _ date: KeyPath<DataElement, Date>, _ unit: Calendar.Component, _ calendar: Calendar?) -> PlottableProjection {
        PlottableProjection { .value(label, $0[keyPath: date], unit: unit, calendar: calendar) }
    }
}
extension PlottableProjection where DataValue.PrimitivePlottable == Date {
    private static func unit(_ label: Text, _ date: KeyPath<DataElement, DataValue>, _ unit: Calendar.Component, _ calendar: Calendar?) -> PlottableProjection {
        if let dates = date as? KeyPath<DataElement, Date>,
           let made = PlottableProjection<DataElement, Date>.date(label, dates, unit, calendar) as? PlottableProjection { return made }
        return .value(label, date)
    }
    public static func value(_ label: Text, _ date: KeyPath<DataElement, DataValue>, unit: Calendar.Component, calendar: Calendar? = nil) -> PlottableProjection {
        self.unit(label, date, unit, calendar)
    }
    public static func value(_ label: some StringProtocol, _ date: KeyPath<DataElement, DataValue>, unit: Calendar.Component, calendar: Calendar? = nil) -> PlottableProjection {
        self.unit(Text(label), date, unit, calendar)
    }
    public static func value(_ labelKey: LocalizedStringKey, _ date: KeyPath<DataElement, DataValue>, unit: Calendar.Component, calendar: Calendar? = nil) -> PlottableProjection {
        self.unit(Text(labelKey), date, unit, calendar)
    }
}

public protocol VectorizedChartContent<DataElement>: ChartContent {
    associatedtype DataElement
}

/// What draws an element: its mark, changed by the styles put on the plot.
typealias EncoreStyle = (AnyChartContent, Any) -> AnyChartContent
protocol EncorePlotted {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent
}

public struct VectorizedLinePlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct VectorizedAreaPlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
private enum Encore {
    /// The marks of `data` in order, told apart by their place.
    static func marks<Data: RandomAccessCollection>(_ data: Data, _ mark: @escaping (Data.Element) -> AnyChartContent, _ style: @escaping EncoreStyle) -> AnyChartContent {
        return AnyChartContent(ForEach(0..<data.count, id: \.self) { offset in
            let element = data[data.index(data.startIndex, offsetBy: offset)]
            return style(mark(element), element)
        })
    }
    static func marks<Content: ChartContent>(_ content: Content, _ style: @escaping EncoreStyle) -> AnyChartContent {
        (content as? any EncorePlotted)?.encoreMarks(style) ?? AnyChartContent(content)
    }
}

// MARK: - Lines

public struct LinePlot<Content> {
    let content: Content
}
extension LinePlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension LinePlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension LinePlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension LinePlot {
    public init<Data: RandomAccessCollection>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, y: PlottableProjection<Data.Element, some Plottable>)
        where Content == VectorizedLinePlotContent<Data> {
        content = VectorizedLinePlotContent(data: data) { AnyChartContent(LineMark(x: x.value($0), y: y.value($0))) }
    }
    public init<Data: RandomAccessCollection>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, y: PlottableProjection<Data.Element, some Plottable>,
                                              series: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedLinePlotContent<Data> {
        content = VectorizedLinePlotContent(data: data) { AnyChartContent(LineMark(x: x.value($0), y: y.value($0), series: series.value($0))) }
    }
}

// MARK: - Areas

public struct AreaPlot<Content> {
    let content: Content
}
extension AreaPlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension AreaPlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension AreaPlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension AreaPlot {
    public init<Data: RandomAccessCollection>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, y: PlottableProjection<Data.Element, some Plottable>,
                                              stacking: MarkStackingMethod = .standard) where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) { AnyChartContent(AreaMark(x: x.value($0), y: y.value($0), stacking: stacking)) }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data, xStart: PlottableProjection<Data.Element, X>, xEnd: PlottableProjection<Data.Element, X>,
                                                            y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) { AnyChartContent(AreaMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y.value($0))) }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, yStart: PlottableProjection<Data.Element, Y>,
                                                            yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) { AnyChartContent(AreaMark(x: x.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0))) }
    }
    public init<Data: RandomAccessCollection>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, y: PlottableProjection<Data.Element, some Plottable>,
                                              series: PlottableProjection<Data.Element, some Plottable>, stacking: MarkStackingMethod = .standard)
        where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) {
            AnyChartContent(AreaMark(x: x.value($0), y: y.value($0), series: series.value($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data, xStart: PlottableProjection<Data.Element, X>, xEnd: PlottableProjection<Data.Element, X>,
                                                            y: PlottableProjection<Data.Element, some Plottable>, series: PlottableProjection<Data.Element, some Plottable>)
        where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) {
            AnyChartContent(AreaMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y.value($0), series: series.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data, x: PlottableProjection<Data.Element, some Plottable>, yStart: PlottableProjection<Data.Element, Y>,
                                                            yEnd: PlottableProjection<Data.Element, Y>, series: PlottableProjection<Data.Element, some Plottable>)
        where Content == VectorizedAreaPlotContent<Data> {
        content = VectorizedAreaPlotContent(data: data) {
            AnyChartContent(AreaMark(x: x.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0), series: series.value($0)))
        }
    }
}

// MARK: - Styles by element

/// A plot whose marks get one more style.
struct EncoreStyledPlot<Base: VectorizedChartContent>: VectorizedChartContent, EncorePlotted {
    typealias DataElement = Base.DataElement
    let base: Base
    let style: (AnyChartContent, Base.DataElement) -> AnyChartContent
    var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ outer: @escaping EncoreStyle) -> AnyChartContent {
        let style = style
        return Encore.marks(base) { mark, element in
            guard let typed = element as? Base.DataElement else { return outer(mark, element) }
            return outer(style(mark, typed), element)
        }
    }
}
extension VectorizedChartContent {
    private func styled(_ style: @escaping (AnyChartContent, DataElement) -> AnyChartContent) -> EncoreStyledPlot<Self> { EncoreStyledPlot(base: self, style: style) }

    public func foregroundStyle(_ keyPath: KeyPath<DataElement, some ShapeStyle>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.foregroundStyle($1[keyPath: keyPath])) }
    }
    public func foregroundStyle(by value: PlottableProjection<DataElement, some Plottable>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.foregroundStyle(by: value.value($1))) }
    }
    public func lineStyle(_ style: KeyPath<DataElement, StrokeStyle>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.lineStyle($1[keyPath: style])) }
    }
    public func lineStyle(by value: PlottableProjection<DataElement, some Plottable>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.lineStyle(by: value.value($1))) }
    }
    public func opacity(_ keyPath: KeyPath<DataElement, CGFloat>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.opacity(Double($1[keyPath: keyPath]))) }
    }
    public func position(by value: PlottableProjection<DataElement, some Plottable>, axis: Axis? = nil, span: MarkDimension = .automatic) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.position(by: value.value($1), axis: axis, span: span)) }
    }
    public func symbol(by value: PlottableProjection<DataElement, some Plottable>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.symbol(by: value.value($1))) }
    }
    public func symbolSize(_ area: KeyPath<DataElement, CGFloat>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.symbolSize($1[keyPath: area])) }
    }
    public func symbolSize(_ size: KeyPath<DataElement, CGSize>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.symbolSize($1[keyPath: size])) }
    }
    public func symbolSize(by value: PlottableProjection<DataElement, some Plottable>) -> some VectorizedChartContent<DataElement> {
        styled { AnyChartContent($0.symbolSize(by: value.value($1))) }
    }
}

// MARK: - Dimensions

#if ENCORE_CHARTS17 || ENCORE_IOS26
public struct MarkDimensions<DataElement>: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    let resolve: (DataElement) -> MarkDimension

    private init(_ resolve: @escaping (DataElement) -> MarkDimension) { self.resolve = resolve }
    public init(floatLiteral value: Double) { self = .fixed(CGFloat(value)) }
    public init(integerLiteral value: Int) { self = .fixed(CGFloat(value)) }
    public static var automatic: Self { Self { _ in .automatic } }
    public static func fixed(_ value: CGFloat) -> Self { Self { _ in .fixed(value) } }
    public static func fixed(_ path: KeyPath<DataElement, CGFloat>) -> Self { Self { .fixed($0[keyPath: path]) } }
    public static func ratio(_ value: CGFloat) -> Self { Self { _ in .ratio(value) } }
    public static func ratio(_ path: KeyPath<DataElement, CGFloat>) -> Self { Self { .ratio($0[keyPath: path]) } }
    public static func inset(_ value: CGFloat) -> Self { Self { _ in .inset(value) } }
    public static func inset(_ path: KeyPath<DataElement, CGFloat>) -> Self { Self { .inset($0[keyPath: path]) } }
}

// MARK: - Bar plots

public struct VectorizedBarPlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct BarPlot<Content> {
    let content: Content
}
extension BarPlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension BarPlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension BarPlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension BarPlot {
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        y: PlottableProjection<Data.Element, some Plottable>,
        width: MarkDimensions<Data.Element> = .automatic,
        height: MarkDimensions<Data.Element> = .automatic,
        stacking: MarkStackingMethod = .standard) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(x: x.value($0), y: y.value($0), width: width.resolve($0), height: height.resolve($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y.value($0), height: height.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>,
        width: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(x: x.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0), width: width.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: CGFloat? = nil,
        yEnd: CGFloat? = nil,
        width: MarkDimensions<Data.Element> = .automatic,
        stacking: MarkStackingMethod = .standard) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(x: x.value($0), yStart: yStart, yEnd: yEnd, width: width.resolve($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>,
        width: MarkDimensions<Data.Element> = .automatic,
        stacking: MarkStackingMethod = .standard) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(x: x.value($0), yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd], width: width.resolve($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: CGFloat? = nil,
        xEnd: CGFloat? = nil,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic,
        stacking: MarkStackingMethod = .standard) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: xStart, xEnd: xEnd, y: y.value($0), height: height.resolve($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic,
        stacking: MarkStackingMethod = .standard) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], y: y.value($0), height: height.resolve($0), stacking: stacking))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        yStart: CGFloat? = nil,
        yEnd: CGFloat? = nil) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: xStart.value($0), xEnd: xEnd.value($0), yStart: yStart, yEnd: yEnd))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: xStart.value($0), xEnd: xEnd.value($0), yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd]))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        xStart: CGFloat? = nil,
        xEnd: CGFloat? = nil,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: xStart, xEnd: xEnd, yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedBarPlotContent<Data> {
        content = VectorizedBarPlotContent(data: data) {
            AnyChartContent(BarMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
}

// MARK: - Point plots

public struct VectorizedPointPlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct PointPlot<Content> {
    let content: Content
}
extension PointPlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension PointPlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension PointPlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension PointPlot {
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedPointPlotContent<Data> {
        content = VectorizedPointPlotContent(data: data) {
            AnyChartContent(PointMark(x: x.value($0), y: y.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        y: CGFloat? = nil) where Content == VectorizedPointPlotContent<Data> {
        content = VectorizedPointPlotContent(data: data) {
            AnyChartContent(PointMark(x: x.value($0), y: y))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        y: KeyPath<Data.Element, CGFloat>) where Content == VectorizedPointPlotContent<Data> {
        content = VectorizedPointPlotContent(data: data) {
            AnyChartContent(PointMark(x: x.value($0), y: $0[keyPath: y]))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: CGFloat? = nil,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedPointPlotContent<Data> {
        content = VectorizedPointPlotContent(data: data) {
            AnyChartContent(PointMark(x: x, y: y.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: KeyPath<Data.Element, CGFloat>,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedPointPlotContent<Data> {
        content = VectorizedPointPlotContent(data: data) {
            AnyChartContent(PointMark(x: $0[keyPath: x], y: y.value($0)))
        }
    }
}

// MARK: - Rectangle plots

public struct VectorizedRectanglePlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct RectanglePlot<Content> {
    let content: Content
}
extension RectanglePlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension RectanglePlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension RectanglePlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension RectanglePlot {
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        y: PlottableProjection<Data.Element, some Plottable>,
        width: MarkDimensions<Data.Element> = .automatic,
        height: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(x: x.value($0), y: y.value($0), width: width.resolve($0), height: height.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y.value($0), height: height.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>,
        width: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(x: x.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0), width: width.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable, Y: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: CGFloat? = nil,
        yEnd: CGFloat? = nil,
        width: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(x: x.value($0), yStart: yStart, yEnd: yEnd, width: width.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>,
        width: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(x: x.value($0), yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd], width: width.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: CGFloat? = nil,
        xEnd: CGFloat? = nil,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart, xEnd: xEnd, y: y.value($0), height: height.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        y: PlottableProjection<Data.Element, some Plottable>,
        height: MarkDimensions<Data.Element> = .automatic) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], y: y.value($0), height: height.resolve($0)))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        yStart: CGFloat? = nil,
        yEnd: CGFloat? = nil) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), yStart: yStart, yEnd: yEnd))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd]))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        xStart: CGFloat? = nil,
        xEnd: CGFloat? = nil,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: xStart, xEnd: xEnd, yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>) where Content == VectorizedRectanglePlotContent<Data> {
        content = VectorizedRectanglePlotContent(data: data) {
            AnyChartContent(RectangleMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd]))
        }
    }
}

// MARK: - Rule plots

public struct VectorizedRulePlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct RulePlot<Content> {
    let content: Content
}
extension RulePlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension RulePlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension RulePlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension RulePlot {
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(x: x.value($0), yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: CGFloat? = nil,
        xEnd: CGFloat? = nil,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(xStart: xStart, xEnd: xEnd, y: y.value($0)))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        xStart: KeyPath<Data.Element, CGFloat>,
        xEnd: KeyPath<Data.Element, CGFloat>,
        y: PlottableProjection<Data.Element, some Plottable>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(xStart: $0[keyPath: xStart], xEnd: $0[keyPath: xEnd], y: y.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        y: CGFloat? = nil) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: y))
        }
    }
    public init<Data: RandomAccessCollection, X: Plottable>(_ data: Data,
        xStart: PlottableProjection<Data.Element, X>,
        xEnd: PlottableProjection<Data.Element, X>,
        y: KeyPath<Data.Element, CGFloat>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(xStart: xStart.value($0), xEnd: xEnd.value($0), y: $0[keyPath: y]))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: CGFloat? = nil,
        yEnd: CGFloat? = nil) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(x: x.value($0), yStart: yStart, yEnd: yEnd))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        x: PlottableProjection<Data.Element, some Plottable>,
        yStart: KeyPath<Data.Element, CGFloat>,
        yEnd: KeyPath<Data.Element, CGFloat>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(x: x.value($0), yStart: $0[keyPath: yStart], yEnd: $0[keyPath: yEnd]))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        x: CGFloat? = nil,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(x: x, yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
    public init<Data: RandomAccessCollection, Y: Plottable>(_ data: Data,
        x: KeyPath<Data.Element, CGFloat>,
        yStart: PlottableProjection<Data.Element, Y>,
        yEnd: PlottableProjection<Data.Element, Y>) where Content == VectorizedRulePlotContent<Data> {
        content = VectorizedRulePlotContent(data: data) {
            AnyChartContent(RuleMark(x: $0[keyPath: x], yStart: yStart.value($0), yEnd: yEnd.value($0)))
        }
    }
}

// MARK: - Sector plots

public struct VectorizedSectorPlotContent<Data: RandomAccessCollection>: VectorizedChartContent, EncorePlotted {
    public typealias DataElement = Data.Element
    let data: Data
    let mark: (Data.Element) -> AnyChartContent
    public var body: some ChartContent { encoreMarks { mark, _ in mark } }
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(data, mark, style) }
}
public struct SectorPlot<Content> {
    let content: Content
}
extension SectorPlot: ChartContent where Content: ChartContent {
    public var body: some ChartContent { content }
}
extension SectorPlot: VectorizedChartContent where Content: VectorizedChartContent {
    public typealias DataElement = Content.DataElement
}
extension SectorPlot: EncorePlotted where Content: ChartContent {
    func encoreMarks(_ style: @escaping EncoreStyle) -> AnyChartContent { Encore.marks(content, style) }
}
extension SectorPlot {
    public init<Data: RandomAccessCollection>(_ data: Data,
        angle: PlottableProjection<Data.Element, some Plottable>,
        innerRadius: MarkDimensions<Data.Element> = .automatic,
        outerRadius: MarkDimensions<Data.Element> = .automatic,
        angularInset: CGFloat? = nil) where Content == VectorizedSectorPlotContent<Data> {
        content = VectorizedSectorPlotContent(data: data) {
            AnyChartContent(SectorMark(angle: angle.value($0), innerRadius: innerRadius.resolve($0), outerRadius: outerRadius.resolve($0), angularInset: angularInset))
        }
    }
    public init<Data: RandomAccessCollection>(_ data: Data,
        angle: PlottableProjection<Data.Element, some Plottable>,
        innerRadius: MarkDimensions<Data.Element> = .automatic,
        outerRadius: MarkDimensions<Data.Element> = .automatic,
        angularInset: KeyPath<Data.Element, CGFloat>) where Content == VectorizedSectorPlotContent<Data> {
        content = VectorizedSectorPlotContent(data: data) {
            AnyChartContent(SectorMark(angle: angle.value($0), innerRadius: innerRadius.resolve($0), outerRadius: outerRadius.resolve($0), angularInset: $0[keyPath: angularInset]))
        }
    }
}

// MARK: - Function plots

private typealias PlotSample17 = EncoreSampling17.Sample

public struct FunctionLinePlotContent: ChartContent {
    let marks: AnyChartContent
    public var body: some ChartContent { marks }
}
extension LinePlot where Content == FunctionLinePlotContent {
    public init(x: Text, y: Text, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        let samples = EncoreSampling17.samples(domain) { parameter in
            let value = function(parameter)
            return PlotSample17(parameter, value, value)
        }
        content = FunctionLinePlotContent(marks: Encore.marks(samples, { point in
            AnyChartContent(LineMark(x: .value(x, point.x), y: .value(y, point.upper),
                series: .value(Text(verbatim: ""), point.segment)))
        }, { mark, _ in mark }))
    }
    public init(x: LocalizedStringKey, y: LocalizedStringKey, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        self.init(x: Text(x), y: Text(y), domain: domain, function: function)
    }
    public init<S0: StringProtocol, S1: StringProtocol>(x: S0, y: S1, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        self.init(x: Text(x), y: Text(y), domain: domain, function: function)
    }
    public init(x: Text, y: Text, t: Text, domain: ClosedRange<Double>,
        function: @escaping @Sendable (Double) -> (x: Double, y: Double)) {
        let samples = EncoreSampling17.samples(domain) { parameter in
            let value = function(parameter)
            return PlotSample17(value.x, value.y, value.y)
        }
        content = FunctionLinePlotContent(marks: Encore.marks(samples, { point in
            AnyChartContent(LineMark(x: .value(x, point.x), y: .value(y, point.upper),
                series: .value(Text(verbatim: ""), point.segment)))
        }, { mark, _ in mark }))
    }
    public init(x: LocalizedStringKey, y: LocalizedStringKey, t: LocalizedStringKey, domain: ClosedRange<Double>,
        function: @escaping @Sendable (Double) -> (x: Double, y: Double)) {
        self.init(x: Text(x), y: Text(y), t: Text(t), domain: domain, function: function)
    }
    public init<S0: StringProtocol, S1: StringProtocol, S2: StringProtocol>(x: S0, y: S1, t: S2, domain: ClosedRange<Double>,
        function: @escaping @Sendable (Double) -> (x: Double, y: Double)) {
        self.init(x: Text(x), y: Text(y), t: Text(t), domain: domain, function: function)
    }
}

public struct FunctionAreaPlotContent: ChartContent {
    let marks: AnyChartContent
    public var body: some ChartContent { marks }
}
extension AreaPlot where Content == FunctionAreaPlotContent {
    public init(x: Text, y: Text, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        let samples = EncoreSampling17.samples(domain) { parameter in
            let value = function(parameter)
            return PlotSample17(parameter, value, value)
        }
        content = FunctionAreaPlotContent(marks: Encore.marks(samples, { point in
            AnyChartContent(AreaMark(x: .value(x, point.x), y: .value(y, point.upper),
                series: .value(Text(verbatim: ""), point.segment)))
        }, { mark, _ in mark }))
    }
    public init(x: LocalizedStringKey, y: LocalizedStringKey, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        self.init(x: Text(x), y: Text(y), domain: domain, function: function)
    }
    public init<S0: StringProtocol, S1: StringProtocol>(x: S0, y: S1, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> Double) {
        self.init(x: Text(x), y: Text(y), domain: domain, function: function)
    }
    public init(x: Text, yStart: Text, yEnd: Text, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> (yStart: Double, yEnd: Double)) {
        let samples = EncoreSampling17.samples(domain) { parameter in
            let value = function(parameter)
            return PlotSample17(parameter, value.yStart, value.yEnd)
        }
        content = FunctionAreaPlotContent(marks: Encore.marks(samples, { point in
            AnyChartContent(AreaMark(x: .value(x, point.x), yStart: .value(yStart, point.lower), yEnd: .value(yEnd, point.upper),
                series: .value(Text(verbatim: ""), point.segment)))
        }, { mark, _ in mark }))
    }
    public init(x: LocalizedStringKey, yStart: LocalizedStringKey, yEnd: LocalizedStringKey, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> (yStart: Double, yEnd: Double)) {
        self.init(x: Text(x), yStart: Text(yStart), yEnd: Text(yEnd), domain: domain, function: function)
    }
    public init<S0: StringProtocol, S1: StringProtocol, S2: StringProtocol>(x: S0, yStart: S1, yEnd: S2, domain: ClosedRange<Double>? = nil,
        function: @escaping @Sendable (Double) -> (yStart: Double, yEnd: Double)) {
        self.init(x: Text(x), yStart: Text(yStart), yEnd: Text(yEnd), domain: domain, function: function)
    }
}
#endif
