import SwiftUI

// Use the stable DynamicProperty wrapper on SDKs where State is also a macro.
typealias ViewState<Value> = SwiftUI.State<Value>
