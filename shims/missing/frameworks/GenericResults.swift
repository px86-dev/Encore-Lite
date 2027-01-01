// Functions with a generic result, which a stand-in that returns zero does not write: the caller goes on with what is in that memory. Muse ended
// as its first page opened, for people with a widget of it on the Home Screen (issue 255). iOS keeps no intent for a widget before 17, where
// Widgets.swift answers, and has no controls before 18.
@_silgen_name("$s9WidgetKit0A4InfoV25widgetConfigurationIntent2ofxSgxm_t10AppIntents0aeF0RzlF")
public func encoreNoWidgetIntent<Intent>(of type: Intent.Type) -> Intent? { nil }
@_silgen_name("$s9WidgetKit11ControlInfoV19configurationIntent2ofxSgxm_t10AppIntents0c13ConfigurationF0RzlF")
public func encoreNoControlIntent<Intent>(of type: Intent.Type) -> Intent? { nil }
