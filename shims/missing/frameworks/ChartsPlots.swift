// LinePlot and AreaPlot of iOS 18: a whole collection as one piece of a chart. Built with -module-abi-name Charts.
// iOS 16 draws marks only, so a plot becomes one mark per element, and a style chosen per element goes to that element's mark.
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
        let elements = Array(data)
        return AnyChartContent(ForEach(elements.indices, id: \.self) { style(mark(elements[$0]), elements[$0]) })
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
        return Encore.marks(base) { mark, element in outer(style(mark, element as! Base.DataElement), element) }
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
