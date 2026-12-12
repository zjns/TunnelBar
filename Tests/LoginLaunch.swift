import AppKit

@main
enum LoginLaunchTests {
    static func main() {
        func event(_ id: AEEventID) -> NSAppleEventDescriptor {
            NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: id,
                                   targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                   transactionID: AETransactionID(kAnyTransactionID))
        }
        precondition(!isLoginLaunch(nil))
        let normal = event(kAEOpenApplication)
        precondition(!isLoginLaunch(normal))
        let login = event(kAEOpenApplication)
        login.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        precondition(isLoginLaunch(login))
        let direct = event(kAEOpenApplication)
        direct.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: keyAELaunchedAsLogInItem)
        precondition(isLoginLaunch(direct))
        let reopen = event(kAEReopenApplication)
        reopen.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        precondition(!isLoginLaunch(reopen))
        print("Manual open, login launch and reopen events OK")
    }
}
