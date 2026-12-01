xquery version "3.1";

(:~ This library module contains XQSuite tests for the TLS-漢學文典 app.
 :
 : @author Christian Wittern
 : @version 0.6.0
 : @see http://wittern.org
 :)

module namespace tests = "http://hxwd.org/apps/tls-app/tests";

import module namespace app = "http://hxwd.org/app" at "app.xql";
import module namespace tlslib="http://hxwd.org/lib" at "tlslib.xql";
import module namespace lu="http://hxwd.org/lib/utils" at "lib/utils.xqm";
import module namespace toc="http://hxwd.org/lib/toc" at "lib/toc.xqm";
import module namespace lxp="http://hxwd.org/lib/export" at "lib/export.xqm";

declare namespace test="http://exist-db.org/xquery/xqsuite";
declare namespace tei= "http://www.tei-c.org/ns/1.0";

declare variable $tests:map := map {1: 1};

declare variable $tests:seg := element {QName("http://www.tei-c.org/ns/1.0", "seg")} {};

declare
    %test:assertEquals("KR_1 KR_2", "KR_1")
    function tests:export-nested-sections() as xs:string* {
        let $body :=
            <tei:body>
                <tei:div><tei:head>Parent</tei:head>
                    <tei:div><tei:head>Child</tei:head><tei:seg xml:id="KR_1">甲</tei:seg></tei:div>
                    <tei:seg xml:id="KR_2">乙</tei:seg>
                </tei:div>
            </tei:body>
        for $key in ("KR_1:1", "KR_1:2")
        let $scope := lxp:scope($body, map { "scope": "section", "section": $key })
        return string-join($scope?segments/@xml:id, " ")
};

declare
    %test:assertEquals("KR_1:first", "KR_2:", "KR_3:third")
    function tests:export-rows-follow-source-order() as xs:string* {
        let $source := (
            <tei:seg xml:id="KR_1">甲</tei:seg>,
            <tei:seg xml:id="KR_2">乙</tei:seg>,
            <tei:seg xml:id="KR_3">丙</tei:seg>
        )
        let $translation := <tei:TEI><tei:text><tei:body>
            <tei:seg corresp="#KR_3">third</tei:seg>
            <tei:seg corresp="#KR_1">first</tei:seg>
            <tei:seg corresp="#KR_1">duplicate</tei:seg>
        </tei:body></tei:text></tei:TEI>
        for $row in lxp:rows(map { "segments": $source }, $translation, map { "include-source": true() })
        return $row?id || ":" || $row?translation
};

declare
    %test:arg('n', 'div')
    %test:assertEquals('<img class="app-logo img-fluid" src="resources/images/hxwd.png" title="TLS"/>')
    function tests:templating-logo($n as xs:string) as node(){
        app:logo(element {$n} {}, $tests:map)
};


declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertXPath('$result/@xml:id = "CH1a0907_CHANT_016-35a.4"')
    %test:assertXPath('namespace-uri($result)="http://www.tei-c.org/ns/1.0"')
    function tests:lu-get-seg($seg-id as xs:string) as element() {
    lu:get-seg($seg-id)
    };

declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertXPath('//div[@id="chunkrow"]')
    %private
    function tests:tlslib-display-chunk($segid as xs:string) as node(){
    let $targetseg := lu:get-seg($segid)
    , $textid := tokenize($segid, "_")[1]
    , $model := map{"textid" : $textid, "title" : lu:get-title($textid)}
    return
        <div>
        {tlslib:display-chunk($targetseg, $model , 15, 15)}
        </div>
};

declare
    %test:args('CH1a0907')
    %test:assertXPath('$result/*:toc/@textid = "CH1a0907"')
    %test:assertXPath('count($result/*:toc/*:entry) > 0')
    function tests:toc-doc($textid as xs:string) as document-node()? {
        toc:doc($textid)
};

declare
    %test:args('CH1a0907_CHANT_016-35a.4')
    %test:assertEquals('CH1a0907')
    function tests:toc-textid-for-seg($seg-id as xs:string) as xs:string? {
        toc:textid-for-seg($seg-id)
};

