func testUSBIdentification() throws {
    let supportedIDs: [(ShuttleModel, Int, Int)] = [
        (.express, 0x0b33, 0x0020),
        (.proV2, 0x0b33, 0x0030),
        (.proV1, 0x0b33, 0x0010),
        (.proV1, 0x0b33, 0x0011),
        (.proV1, 0x05f3, 0x0240),
    ]
    for (model, vendorID, productID) in supportedIDs {
        try expect(ShuttleModel(vendorID: vendorID, productID: productID) == model,
                   "USB pair \(vendorID):\(productID) identifies \(model.name)")
    }
    try expect(ShuttleModel(vendorID: 0x0b33, productID: 0x0240) == nil, "The rebranded Pro v1 requires its own vendor ID")
    try expect(ShuttleModel(vendorID: 0x05f3, productID: 0x0030) == nil, "The Pro v2 requires the Contour vendor ID")
    try expect(ShuttleModel(vendorID: 0x0b33, productID: 0xffff) == nil, "An unknown product ID does not identify a Shuttle")
}
