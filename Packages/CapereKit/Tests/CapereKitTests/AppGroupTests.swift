import Foundation
import Testing

@testable import CapereKit

@Test func aBundleWithoutTheKeyHasNoGroup() {
    // The test runner's bundle has no `AppGroup` key, like a target missing it in project.yml.
    #expect(AppGroup.identifier(in: .main) == nil)
    #expect(AppGroup.containerURL(in: .main) == nil)
}
