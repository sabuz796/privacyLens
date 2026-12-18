import Carbon
import XCTest
@testable import PrivacyLens

final class AppDelegateTests: XCTestCase {
    private func openEvent(marker: OSType?) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
                                           eventID: AEEventID(kAEOpenApplication),
                                           targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        if let marker {
            event.setParam(NSAppleEventDescriptor(enumCode: marker), forKeyword: AEKeyword(keyAEPropData))
        }
        return event
    }

    func testOnlyMarkedOpenEventIsALoginLaunch() {
        XCTAssertTrue(AppDelegate.isLoginLaunch(openEvent(marker: OSType(keyAELaunchedAsLogInItem))))
        XCTAssertFalse(AppDelegate.isLoginLaunch(openEvent(marker: nil)))
        XCTAssertFalse(AppDelegate.isLoginLaunch(nil))
    }

    func testDockIconRules() {
        XCTAssertTrue(AppDelegate.showsDockIcon(dock: true, menuBar: true, quiet: false))
        XCTAssertFalse(AppDelegate.showsDockIcon(dock: false, menuBar: true, quiet: false))
        XCTAssertFalse(AppDelegate.showsDockIcon(dock: true, menuBar: true, quiet: true))  // login start
        // No menu bar icon: the Dock icon is the only way back in.
        XCTAssertTrue(AppDelegate.showsDockIcon(dock: false, menuBar: false, quiet: false))
        XCTAssertTrue(AppDelegate.showsDockIcon(dock: true, menuBar: false, quiet: true))
    }
}
