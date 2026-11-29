import SwiftUI

// Resolve the property wrapper on Command Line Tools SDKs that also declare a State macro.
typealias ViewState<Value> = SwiftUI.State<Value>
