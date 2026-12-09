#if canImport(XCTest)
import XCTest
#endif
import BellHopCore
import Foundation

final class OnlineSoundsTests: XCTestCase {
    func testParseAPI() throws {
        let json = """
        {"count":120,"next":"https://www.myinstants.com/api/v1/instants/?format=json&name=airhorn&page=2","previous":null,
         "results":[{"name":"rap airhorns ","slug":"rap-airhorns","sound":"https://www.myinstants.com/media/sounds/rap.mp3","description":"loud","tags":""},
                    {"name":"Rel","slug":"rel","sound":"/media/sounds/rel.mp3","description":null},
                    {"name":"broken","slug":"b","sound":null}]}
        """
        let page = try MyInstants.parseAPI(Data(json.utf8))
        XCTAssertEqual(page.total, 120)
        XCTAssertEqual(page.results.count, 2)
        XCTAssertEqual(page.results[0].name, "rap airhorns")
        XCTAssertEqual(page.results[1].soundURL.absoluteString, "https://www.myinstants.com/media/sounds/rel.mp3")
        XCTAssertEqual(page.next?.absoluteString.contains("page=2"), true)
    }

    func testParseHTML() {
        let html = """
        <button class="small-button" onclick="play('/media/sounds/dj-airhorn.mp3', 'loader-26509', 'dj-airhorn')" title="Play DJ Airhorn sound" type="button">
        <button class="small-button" onclick="play('/media/sounds/dj-airhorn.mp3', 'loader-26509', 'dj-airhorn')" title="Play DJ Airhorn sound" type="button">
        <button class="small-button" onclick="play('/media/sounds/x.mp3', 'loader-1', 'tom-jerry')" title="Play Tom &amp; Jerry sound" type="button">
        """
        let r = MyInstants.parseSearchHTML(html)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].name, "DJ Airhorn")
        XCTAssertEqual(r[0].soundURL.absoluteString, "https://www.myinstants.com/media/sounds/dj-airhorn.mp3")
        XCTAssertEqual(r[1].name, "Tom & Jerry")
    }

    func testURLs() {
        XCTAssertEqual(MyInstants.apiURL(query: "air horn", page: 2).absoluteString,
                       "https://www.myinstants.com/api/v1/instants/?format=json&name=air%20horn&page=2")
    }
}
