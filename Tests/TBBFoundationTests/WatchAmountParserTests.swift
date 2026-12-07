import Testing
@testable import TBBFoundation

@Test func watchAmountParserRejectsAmbiguousPrecisionAndOverflow() {
    #expect(WatchAmountParser.minorUnits("12.3", fractionDigits: 2, decimalSeparator: ".") == 1230)
    #expect(WatchAmountParser.minorUnits("12,34", fractionDigits: 2, decimalSeparator: ",") == 1234)
    #expect(WatchAmountParser.minorUnits("100", fractionDigits: 0, decimalSeparator: ".") == 100)
    for value in ["0", "-1", "1.001", "1.2.3", "1abc", ".50", "1,", "9223372036854775808"] {
        #expect(WatchAmountParser.minorUnits(value, fractionDigits: 2, decimalSeparator: ".") == nil)
    }
}
