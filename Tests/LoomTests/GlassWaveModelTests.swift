import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class GlassWaveModelTests: XCTestCase {
    func testAWaveKeepsItsArguments() throws {
        let runtime = try loomRuntime("state l = 0.5\nGlassWave(level: l, max: 2, crests: 2, rest: 40, travel: 0, colors: [\"red\", \"#0000ff\"], seed: 3)", encoded: true)
        let style = try XCTUnwrap(([runtime.root] + runtime.root.children).first { $0.kind == .glassWave }).style
        XCTAssertEqual(style.value, 0.5)
        guard case let .record(fields) = style.glassWave else { return XCTFail("the arguments are a record") }
        XCTAssertEqual(["rest", "max", "travel", "crests", "seed"].map { fields[$0]?.asDouble }, [40, 2, 0, 2, 3])
        XCTAssertEqual(fields["colors"]?.asList?.count, 2)
        XCTAssertFalse(PropKey.value.affectsLayout, "a level change lays nothing out")
        for bad in ["GlassWave(0.5)", "GlassWave(level: 1, level: 2)", "GlassWave(speed: 1)"] { XCTAssertThrowsError(try LoomCompiler.compile(bad), bad) }
    }
}
