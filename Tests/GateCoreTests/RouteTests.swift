import Foundation
import Testing
@testable import GateCore

@Suite("Проверка сервера и срока допуска")
struct RouteTests {
    let key = "ssh-ed25519 " + Data([0,0,0,11]+Array("ssh-ed25519".utf8)+[0,0,0,32]+Array(repeating:0x56,count:32)).base64EncodedString()
    private func example(_ v6: String? = nil) -> HostProfile {
        HostProfile(address:"192.0.2.4", port:2222, user:"mac", hostKey:key, exitIPv6:v6)
    }
    @Test("Нужны и подтверждённый адрес, и правильная страна")
    func proof() throws {
        let both = example("2001:db8:1::3")
        #expect(try HostProfile.read(JSONEncoder().encode(both)) == both)
        #expect(try HostProfile.read(JSONEncoder().encode(example())) == example())
        for bad in ["::","::1","garbage","::ffff:192.0.2.4","2001:db8::1\n","fe80::1","2001:db8::1%en0","fc00::1"] {
            #expect(!example(bad).valid)
        }
        func test(_ ip:String,_ cc:String="DE", _ bothFamilies:Bool=true) -> Bool {
            RouteProof.accepts(Data(#"{"ip":"\#(ip)","country":"\#(cc)"}"#.utf8),
                               profile:bothFamilies ? both : example())
        }
        #expect(test("192.0.2.4"))
        #expect(test("2001:db8:1::3"))
        #expect(test("2001:0db8:0001::3"))
        #expect(!test("2001:db8:1::3","DE",false))
        #expect(!test("192.0.2.4","NL"))
        #expect(!test("192.0.2.4","de"))
        #expect(!test("192.0.2.5"))
        #expect(!test("2001:db8:1::4"))
        #expect(!test(""))
        #expect(!RouteProof.accepts(Data("{}".utf8),profile:both))
        #expect(!RouteProof.accepts(Data(repeating:65,count:1100),profile:both))
    }
    @Test("Повторная проверка только для текущей попытки до истечения допуска")
    func expiry() {
        let gate = RouteLease()
        let first=UUID()
        let next=UUID()
        let start = ContinuousClock.now
        gate.reset(first)
        #expect(!gate.fresh(first,at:start))
        #expect(gate.confirm(first,at:start))
        #expect(gate.fresh(first,at:start + .seconds(30)))
        #expect(gate.confirm(first,at:start + .seconds(40)))
        #expect(gate.fresh(first,at:start + .seconds(65)))
        #expect(!gate.fresh(first,at:start + .seconds(100)))
        #expect(!gate.confirm(first,at:start + .seconds(101)))
        gate.reset(next)
        #expect(!gate.confirm(first,at:start + .seconds(102)))
        #expect(gate.confirm(next,at:start + .seconds(103)))
        gate.cancel()
        #expect(!gate.fresh(next,at:start + .seconds(104)))
        #expect(!gate.confirm(next,at:start + .seconds(104)))
    }
}
