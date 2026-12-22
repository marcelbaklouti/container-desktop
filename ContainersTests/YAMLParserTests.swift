import Testing
@testable import Containers

struct YAMLParserTests {
    @Test func readsAnchorsAliasesAndMergeKeys() throws {
        let value = try YAMLParser.parse("""
        x-base: &base
          image: app:1
          environment: &env { A: "1", B: two }
        services:
          web:
            <<: *base
            image: app:2
          job:
            <<: [*base, {command: run}]
            environment:
              <<: *env
              B: three
        """)
        #expect(value["services"]?["web"]?.string("image") == "app:2")
        #expect(value["services"]?["web"]?["environment"]?.string("A") == "1")
        #expect(value["services"]?["job"]?.string("command") == "run")
        #expect(value["services"]?["job"]?["environment"]?.string("B") == "three")
        #expect(value["services"]?["job"]?["environment"]?.string("A") == "1")
    }

    @Test func readsBlockScalars() throws {
        let value = try YAMLParser.parse("""
        literal: |
          set -e

            echo "hi" # kept
          exit 0
        stripped: |-
          one
          two

        folded: >
          a long
          command

          next
        last: end
        """)
        #expect(value.string("literal") == "set -e\n\n  echo \"hi\" # kept\nexit 0\n")
        #expect(value.string("stripped") == "one\ntwo")
        #expect(value.string("folded") == "a long command\nnext\n")
        #expect(value.string("last") == "end")
    }

    @Test func readsFlowCollectionsAcrossLines() throws {
        let value = try YAMLParser.parse("""
        test: ["CMD", "curl", "-f",
               "http://localhost:80"] # trailing
        map: {a: 1, "b c": [x, y], url: http://host:80/x, v: ${V:-{}}}
        empty: []
        """)
        #expect(value["test"]?.strings == ["CMD", "curl", "-f", "http://localhost:80"])
        #expect(value["map"]?.string("url") == "http://host:80/x")
        #expect(value["map"]?["b c"]?.strings == ["x", "y"])
        #expect(value["map"]?.string("v") == "${V:-{}}")
        #expect(value["empty"] == .sequence([]))
    }

    @Test func readsScalarStylesAndNulls() throws {
        let value = try YAMLParser.parse("""
        plain: one two
          three
        single: 'it''s'
        double: "a\\tb\\u00e9 \\
          joined"
        nothing:
        tilde: ~
        empty: ""
        port: 0.0.0.0:80:80
        "quoted key": yes
        """)
        #expect(value.string("plain") == "one two three")
        #expect(value.string("single") == "it's")
        #expect(value.string("double") == "a\tbé joined")
        #expect(value["nothing"] == .null)
        #expect(value["tilde"] == .null)
        #expect(value["empty"] == .scalar(""))
        #expect(value.string("port") == "0.0.0.0:80:80")
        #expect(value["quoted key"]?.isTrue == true)
    }

    @Test func readsNestedAndUnindentedSequences() throws {
        let value = try YAMLParser.parse("list:\n- name: a\n  ports:\n  - 1\n  - 2\n- - x\n  - y\nafter: z")
        #expect(value["list"]?.items?.first?["ports"]?.strings == ["1", "2"])
        #expect(value["list"]?.items?.last?.strings == ["x", "y"])
        #expect(value.string("after") == "z")
    }

    @Test(arguments: [
        ("a: 1\n\tb: 2", 2), ("a: [1, 2", 1), ("a: \"open", 1), ("a: *missing", 1), ("a:\n  b: 1\n c: 2", 3), ("a: 1\njust text", 2),
    ])
    func reportsTheLineOfAnError(source: String, line: Int) {
        #expect { try YAMLParser.parse(source) } throws: { ($0 as? YAMLError)?.line == line }
    }
}
