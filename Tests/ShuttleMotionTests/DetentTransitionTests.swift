func testCrossedDetents() throws {
    let clockwise = ShuttleMovement(from: -2, to: 2)
    try expect(clockwise.direction == 1 && clockwise.control == .shuttleTransition(from: -2, to: 2),
               "A jump retains the exact reported endpoints")
    try expect(clockwise.crossedControls == [
        .shuttleTransition(from: -2, to: -1), .shuttleTransition(from: -1, to: 0),
        .shuttleTransition(from: 0, to: 1), .shuttleTransition(from: 1, to: 2),
    ], "A clockwise jump visits consecutive detents in report order")

    let counterclockwise = ShuttleMovement(from: 2, to: -2)
    try expect(counterclockwise.direction == -1 && counterclockwise.crossedControls == [
        .shuttleTransition(from: 2, to: 1), .shuttleTransition(from: 1, to: 0),
        .shuttleTransition(from: 0, to: -1), .shuttleTransition(from: -1, to: -2),
    ], "A counterclockwise jump reverses the order and direction of each transition")

    let adjacent = ShuttleMovement(from: 7, to: 6)
    try expect(adjacent.crossedControls == [adjacent.control], "An adjacent report crosses exactly one transition")
}
