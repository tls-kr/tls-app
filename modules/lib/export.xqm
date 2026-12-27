xquery version "3.1";

(:~
 : Library module for exporting to external formats
 :
 : @author Christian Wittern
 : @date 2024-01-09
 :)

module namespace lxp="http://hxwd.org/lib/export";

import module namespace tu="http://hxwd.org/utils" at "../tlsutils.xql";


import module namespace config="http://hxwd.org/config" at "../config.xqm";

import module namespace lmd="http://hxwd.org/lib/metadata" at "metadata.xqm";
import module namespace lu="http://hxwd.org/lib/utils" at "utils.xqm";
import module namespace lrh="http://hxwd.org/lib/render-html" at "render-html.xqm";
import module namespace ltr="http://hxwd.org/lib/translation" at "translation.xqm";
import module namespace lus="http://hxwd.org/lib/user-settings" at "user-settings.xqm";
import module namespace dbu="http://exist-db.org/xquery/utility/db" at "../db-utility.xqm";

import module namespace toc="http://hxwd.org/lib/toc" at "toc.xqm";
import module namespace docx="http://hxwd.org/lib/export-docx" at "export-docx.xqm";

declare namespace fo="http://www.w3.org/1999/XSL/Format";
declare namespace exerr="http://www.exist-db.org/xqt-errors/";
declare namespace repo="http://exist-db.org/xquery/repo";
declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

(:~
 The $map needs to contain a format function, eg
 $format := function($seg, $tr, $map) {
    "|" || $seg || "|" || $tr || "|&#10;"
    }
:)

declare function lxp:process-segs($map){
 let $segs := lu:get-seg-sequence-by-id($map?start-seg-id, $map?end-seg-id)
 return
 (
 for $seg in $segs
 let $s := string-join(lrh:proc-seg($seg, map{'punc' : 'yes'}) ) => normalize-space()
 , $t := ltr:get-translation-seg-by-id($map?trans-id , $seg/@xml:id)[1]
 return $map?format-function($s, $t, map{}) 
 , "&#10;[[https://hxwd.org/textview.html?location=" || $map?start-seg-id || "][" || lmd:get-metadata($segs[1], "title") || "/" || lmd:get-metadata($segs[1], "head") || "]]"
 , "" || ltr:translation-cit-from-id($map?trans-id)
 , "&#10;"
 , "&#10;"
 )
};

declare function lxp:process-all-segs($map){
 let $segs := lu:get-seg-sequence-by-id($map?start-seg-id, $map?end-seg-id)
 , $textid := tokenize($map?start-seg-id, "_")[1]
 , $tr := for $t in ltr:find-translators($textid) return $t/ancestor::tei:TEI
 return
 (
 for $seg in $segs
 let $s := string-join(lrh:proc-seg($seg, map{'punc' : 'yes'}) ) => normalize-space()
 , $sid := $seg/@xml:id
 , $trs := for $ts in $tr//tei:seg[@corresp="#"||$sid]
          let $trid := lmd:get-metadata($ts, "textid")
          , $date := lmd:get-metadata($ts, "date")[1]
          order by $date
          return $ts

 return $map?format-function($s, $trs, map{}) 
 , "&#10;[[https://hxwd.org/textview.html?location=" || $map?start-seg-id || "][" || lmd:get-metadata($segs[1], "title") || "/" || lmd:get-metadata($segs[1], "head") || "]]"
 , "" || ltr:translation-cit-from-id($map?trans-id)
 , "&#10;"
 , "&#10;"
 )
};


(: The dialog and the endpoint use the same source and translation checks. :)
declare function lxp:selection($textid as xs:string, $trid as xs:string) as map(*) {
    if (not(lu:can-create-translation-file())) then
        error(xs:QName("lxp:forbidden"), "Translation downloads require TLS membership.")
    else if (not(matches($textid, "^[A-Za-z0-9_.:\-]+$")) or
        not(matches($trid, "^[A-Za-z0-9_.:\-]+$"))) then
        error(xs:QName("lxp:invalid"), "Invalid text or translation identifier.")
    else
        let $source := (lu:get-doc($textid))[1]
        let $translation := (ltr:get-translation-file($trid))[1]
        return
            if (empty($source/tei:text/tei:body) or
                not(ltr:is-export-translation($translation)) or
                not($translation/tei:teiHeader/tei:fileDesc/tei:sourceDesc//tei:bibl/@corresp = ("#" || $textid))) then
                error(xs:QName("lxp:missing"), "The selected translation or its local source is unavailable.")
            else if (not(ltr:export-allowed($translation))) then
                error(xs:QName("lxp:forbidden"), "The selected translation is unavailable for download.")
            else map { "source": $source, "translation": $translation }
};

declare function lxp:sections($body as element(tei:body)) as element()* {
    toc:walk-divs($body/tei:div, 1)
};

declare function lxp:segment-limit() as xs:positiveInteger {
    let $limit := ($config:get-config//repo:export-pdf/@max-segments)[1]
    return xs:positiveInteger(if ($limit castable as xs:positiveInteger) then $limit else 50000)
};

declare function lxp:check-size($scope as map(*), $limit as xs:positiveInteger) as empty-sequence() {
    if (count(subsequence($scope?segments, 1, $limit + 1)) > $limit) then
        error(xs:QName("lxp:too-large"), "Translation exports are limited to " || $limit ||
            " source segments per file. Download a whole-text part, a smaller section, or the displayed page.")
    else ()
};

declare function lxp:part-count($segments as xs:integer, $limit as xs:positiveInteger) as xs:integer {
    ($segments + $limit - 1) idiv $limit
};

(: Legacy TLS texts record juan in the ID of the opening segment,
 : for example CH7x2046_CHANT_046-h2s2. Use the division boundary,
 : since trailing segments can carry the next number in their IDs. :)
declare function lxp:juan-boundaries($body as element(tei:body)?) as map(*)* {
    let $explicit := $body//tei:div[@type = "juan"]
    let $divisions := if (exists($explicit)) then $explicit else $body/tei:div
    let $starts :=
        for $division in $divisions
        let $first := string(($division//tei:seg[@xml:id])[1]/@xml:id)
        where $first != ""
        let $encoded := analyze-string($first, "_([0-9]{3,})-[^_]+$")/fn:match/fn:group/string()
        let $label := (normalize-space($division/@n)[exists($explicit) and . != ""], $encoded)[1]
        let $number := if ($label castable as xs:integer) then xs:integer($label) else ()
        let $juan := if (exists($number)) then (if ($number gt 0) then string($number) else ()) else $label
        where exists($juan) or exists($explicit)
        return map { "id": $first, "juan": $juan, "direct": exists($division/parent::tei:body) }
    for $start at $i in $starts
    where exists($explicit) or $i = 1 or $start?juan ne $starts[$i - 1]?juan
    return $start
};

declare function lxp:split-unit($unit as map(*), $limit as xs:positiveInteger) as map(*)* {
    let $parts := lxp:part-count($unit?count, $limit)
    for $n in 1 to $parts
    let $offset := ($n - 1) * $limit
    return map {
        "start": $unit?start + $offset,
        "count": min(($limit, $unit?count - $offset)),
        "juans": $unit?juans,
        "portion": if (exists($unit?juans) and $parts gt 1) then " (portion " || $n || " of " || $parts || ")" else ()
    }
};

declare function lxp:parts($segments as element(tei:seg)*, $limit as xs:positiveInteger) as map(*)* {
    let $count := count($segments)
    let $whole := map { "start": 1, "count": $count }
    let $body := ($segments[1]/ancestor::tei:body)[1]
    let $boundaries :=
        if ($count gt $limit) then lxp:juan-boundaries($body)
        else ()
    return
        if (empty($boundaries)) then lxp:split-unit($whole, $limit)
        else
            let $by-id := map:merge(for $boundary in $boundaries return map:entry($boundary?id, $boundary))
            let $starts :=
                if (every $boundary in $boundaries satisfies $boundary?direct) then
                    (: Count the top-level divisions instead of walking every segment. :)
                    fold-left($body/*, map { "pos": 1, "starts": () }, function($state, $child) {
                        let $ids := $child/descendant-or-self::tei:seg/@xml:id
                        let $boundary := $by-id(string($ids[1]))
                        let $start :=
                            if (exists($ids) and ($state?pos = 1 or exists($boundary))) then
                                map { "start": $state?pos, "juans": $boundary?juan }
                            else ()
                        return map { "pos": $state?pos + count($ids), "starts": ($state?starts, $start) }
                    })?starts
                else
                    for $id at $pos in $segments/@xml:id
                    let $boundary := $by-id(string($id))
                    where $pos = 1 or exists($boundary)
                    return map { "start": $pos, "juans": $boundary?juan }
            let $units :=
                for $start at $i in $starts
                let $end := ($starts[$i + 1]?start, $count + 1)[1]
                return map:put($start, "count", $end - $start?start)
            let $packed := fold-left($units, map { "finished": (), "current": () },
                function($state, $unit) {
                    let $current := $state?current
                    return
                        if ($unit?count gt $limit) then
                            map { "finished": ($state?finished, $current, lxp:split-unit($unit, $limit)), "current": () }
                        else if (empty($current) or $current?count + $unit?count gt $limit) then
                            map { "finished": ($state?finished, $current), "current": $unit }
                        else
                            map:put($state, "current", map {
                                "start": $current?start,
                                "count": $current?count + $unit?count,
                                "juans": ($current?juans, $unit?juans)
                            })
                })
            return ($packed?finished, $packed?current)
};

declare function lxp:juan-label($part as map(*)) as xs:string? {
    let $juans := $part?juans
    return
        if (empty($juans)) then ()
        else
            let $consecutive := count($juans) gt 1 and
                (every $i in 2 to count($juans) satisfies
                    ($juans[$i] castable as xs:integer and $juans[$i - 1] castable as xs:integer and
                    number($juans[$i]) = number($juans[$i - 1]) + 1))
            let $range := if ($consecutive) then $juans[1] || "–" || $juans[last()] else string-join($juans, ", ")
            return "Juan " || $range || $part?portion
};

declare function lxp:whole-scope($segments as element(tei:seg)*, $part as item()?, $limit as xs:positiveInteger) as map(*) {
    if (empty($part)) then map { "label": "Whole text", "segments": $segments }
    else
        let $layout := lxp:parts($segments, $limit)
        let $parts := count($layout)
        let $number := if ($part castable as xs:positiveInteger) then xs:integer($part) else ()
        let $selected := $layout[$number]
        return
            if (empty($selected)) then
                error(xs:QName("lxp:invalid"), "That export part is unavailable. Reopen the export dialog.")
            else
                map {
                    "label": string-join(("Whole text · Part " || $number || " of " || $parts, lxp:juan-label($selected)), " · "),
                    "segments": subsequence($segments, $selected?start, $selected?count),
                    "file-part": "part-" || $number || "-of-" || $parts
                }
};

declare function lxp:scope($body as element(tei:body), $params as map(*)) as map(*) {
    let $segments := $body//tei:seg[@xml:id]
    return
    if (exists($params?part) and $params?scope != "all") then
        error(xs:QName("lxp:invalid"), "Parts are available for whole-text exports.")
    else switch ($params?scope)
        case "all" return lxp:whole-scope($segments, $params?part, lxp:segment-limit())
        case "page" return
            let $start := $segments[@xml:id = $params?start][1]
            let $end := $segments[@xml:id = $params?end][1]
            return
                if (empty($start) or empty($end) or $end << $start) then
                    error(xs:QName("lxp:invalid"), "The displayed page has an invalid segment range. Reload the text and try again.")
                else map {
                    "label": "Displayed page",
                    "segments": $segments[not(. << $start or . >> $end)]
                }
        case "section" return
            let $entry := lxp:sections($body)[(@first-seg || ":" || @level) = $params?section][1]
            let $start := $segments[@xml:id = $entry/@first-seg][1]
            let $division := $start/ancestor::tei:div[count(ancestor::tei:div) + 1 = $entry/@level]
            return
                if (empty($division)) then error(xs:QName("lxp:invalid"), "The selected section is unavailable. Reopen the export dialog.")
                else map {
                    "label": string($entry/@title),
                    "segments": $division//tei:seg[@xml:id]
                }
        default return error(xs:QName("lxp:invalid"), "Choose a valid export scope.")
};

(: Match the commentary background used by the text view. :)
declare variable $lxp:commentary-background := "#f3faf0";

declare function lxp:rows($scope as map(*), $translation as element(tei:TEI), $params as map(*)) as map(*)* {
    let $index := map:merge(
        for $segment in $translation/tei:text/tei:body//tei:seg[@corresp]
        let $ref := string($segment/@corresp)
        where starts-with($ref, "#")
        return map:entry(substring($ref, 2), $segment),
        map { "duplicates": "use-first" }
    )
    for $segment in $scope?segments
    let $id := string($segment/@xml:id)
    let $translation-segment := $index($id)
    let $translated := normalize-space(string-join(lrh:tr-seg($translation-segment, map {}) ! string(.)))
    where $params?include-source or $translated != ""
    return map {
        "id": $id,
        "segment": $segment,
        "heading": exists(($segment, $translation-segment)/ancestor::tei:head),
        "commentary": ($segment/@type, $translation-segment/@type,
                        ($segment, $translation-segment)/ancestor::tei:div/@type) = ("comm", "commentary"),
        "source": if ($params?include-source) then
            normalize-space(string-join(lrh:proc-seg($segment, map { "punc": true() }) ! string(.)))
            else "",
        "translation": $translated
    }
};

(: Select the Han fonts explicitly. FOP 2.8 can map supplementary glyphs
 : incorrectly if they fall through the same font as the BMP Han glyphs. :)
declare function lxp:pdf-text($value as xs:string) as item()* {
    for $part in analyze-string($value, "(\p{Co}+)|([𠀀-𿿽]+)|([⺀-鿿豈-﫿]+)")/*
    return
        if ($part/fn:group[@nr = "1"]) then
            for $codepoint in string-to-codepoints($part)
            return "[private-use character " || $codepoint || "]"
        else if ($part/fn:group[@nr = "2"]) then
            <fo:inline font-family="TLS Han B">{string($part)}</fo:inline>
        else if ($part/fn:group[@nr = "3"]) then
            <fo:inline font-family="TLS Han A">{string($part)}</fo:inline>
        else text {string($part)}
};

(: The destination is the first row actually printed within each division.
 : Translation-only exports may omit the division's opening segments. :)
declare function lxp:bookmarks($divisions as element(tei:div)*, $segments as element(tei:seg)*) as element(fo:bookmark)* {
    if (empty($segments)) then ()
    else
        for $division in $divisions
        let $last := ($division//tei:seg[@xml:id])[last()]
        where exists($last) and not($segments[last()] << $division or $segments[1] >> $last)
        let $within := $segments[. >> $division and not(. >> $last)]
        where exists($within)
        let $title := normalize-space(string($division/tei:head[1]))
        let $children := lxp:bookmarks($division/tei:div, $within)
        return
            if ($title = "") then $children
            else <fo:bookmark internal-destination="seg-{$within[1]/@xml:id}" starting-state="hide">
                <fo:bookmark-title>{$title}</fo:bookmark-title>
                {$children}
            </fo:bookmark>
};

declare function lxp:row-label($row as map(*), $params as map(*)) as element(fo:block)? {
    if ($params?include-segid) then
        <fo:block font-size="8pt" color="#46564a" keep-with-next.within-page="always">{$row?id}</fo:block>
    else ()
};

declare function lxp:parallel-columns() as element(fo:table-column)+ {
    (
        <fo:table-column column-width="proportional-column-width(2)"/>,
        <fo:table-column column-width="proportional-column-width(3)"/>
    )
};

declare function lxp:row-text($text as xs:string, $row as map(*)) as element(fo:block) {
    <fo:block>{
        if ($row?heading) then (
            attribute font-size {"13pt"},
            attribute font-weight {"bold"}
        ) else (),
        lxp:pdf-text($text)
    }</fo:block>
};

declare function lxp:cell-style($row as map(*)) as attribute()* {
    (
        if ($row?commentary) then attribute background-color {$lxp:commentary-background} else (),
        if ($row?heading) then attribute padding-top {"9pt"} else ()
    )
};

declare function lxp:segment-url($id as xs:string) as xs:string {
    "https://hxwd.org/textview.html?location=" || encode-for-uri($id) || "&amp;prec=2&amp;foll=28"
};

declare function lxp:page-marker($id as xs:string) as element(fo:marker) {
    let $url := lxp:segment-url($id)
    return
        <fo:marker marker-class-name="export-page-location">
            <fo:basic-link external-destination="url('{$url}')">{$url}</fo:basic-link>
        </fo:marker>
};

declare function lxp:pdf-body($rows as map(*)*, $params as map(*)) as element()* {
    if ($params?include-source) then
        <fo:table table-layout="fixed" width="100%">
            {lxp:parallel-columns()}
            {for $row in $rows
                (: FOP registers markers on table bodies across split rows. :)
                return <fo:table-body>
                    {lxp:page-marker($row?id)}
                    <fo:table-cell padding="4pt" border-top="0.5pt solid #ccc">
                        {lxp:cell-style($row)}
                        <fo:block id="seg-{$row?id}">
                            {lxp:row-label($row, $params)}
                            {lxp:row-text($row?source, $row)}
                        </fo:block>
                    </fo:table-cell>
                    <fo:table-cell padding="4pt" border-top="0.5pt solid #ccc">
                        {lxp:cell-style($row)}
                        {lxp:row-text($row?translation, $row)}
                    </fo:table-cell>
                </fo:table-body>}
        </fo:table>
    else
        for $row in $rows
        return <fo:block id="seg-{$row?id}" space-after="5pt">{
            if ($row?commentary) then attribute background-color {$lxp:commentary-background} else (),
            if ($row?heading) then attribute space-before {"6pt"} else (),
            lxp:page-marker($row?id),
            lxp:row-label($row, $params),
            lxp:row-text($row?translation, $row)
        }</fo:block>
};

declare function lxp:translation-date($translation as element(tei:TEI)?) as xs:string? {
    let $catalog-date := string(try { lmd:get-metadata($translation, "date")[1] } catch * { () })
    return
        if (not($catalog-date = ("", "9999"))) then $catalog-date
        else
            let $creation := lmd:get-metadata($translation, "date-node")[1]
            let $recorded := normalize-space(string(($creation/@when, $creation)[1]))
            return analyze-string($recorded, "^\d{4}(-\d{2}-\d{2})?")/fn:match/string()
};

declare function lxp:running-header($credit as xs:string, $date as xs:string?, $bilingual as xs:boolean) as element(fo:static-content) {
    let $label := string-join(($credit[. != ""], $date), " · ")
    let $translation := lxp:pdf-text(($label[. != ""], "Translation")[1])
    return
        <fo:static-content flow-name="xsl-region-before">
            <fo:block font-size="9pt" color="#46564a" border-bottom="0.5pt solid #ccc">
                {if ($bilingual) then
                    <fo:table table-layout="fixed" width="100%">
                        {lxp:parallel-columns()}
                        <fo:table-body>
                            <fo:table-row>
                                <fo:table-cell padding="4pt"><fo:block>{lxp:pdf-text("原文")}</fo:block></fo:table-cell>
                                <fo:table-cell padding="4pt"><fo:block>{$translation}</fo:block></fo:table-cell>
                            </fo:table-row>
                        </fo:table-body>
                    </fo:table>
                else <fo:block padding-bottom="4pt">{$translation}</fo:block>}
                <fo:block font-size="8pt" padding-left="4pt" padding-bottom="3pt" color="#174b85">
                    <fo:retrieve-marker retrieve-class-name="export-page-location"
                        retrieve-position="first-including-carryover" retrieve-boundary="page"/>
                </fo:block>
            </fo:block>
        </fo:static-content>
};

declare function lxp:document-metadata($selection as map(*), $scope as map(*), $rows as map(*)+, $params as map(*)) as map(*) {
    map {
        "title": (lmd:get-metadata($selection?source, "title"), $params?textid)[1],
        "translation-title": lmd:get-metadata($selection?translation, "title"),
        "credit": string-join(lmd:get-metadata($selection?translation, "resp") ! normalize-space(.), ", "),
        "date": lxp:translation-date($selection?translation),
        "scope": $scope?label,
        "url": lxp:segment-url($rows[1]?id)
    }
};

declare function lxp:pdf-document($selection as map(*), $scope as map(*), $rows as map(*)+, $params as map(*)) as element(fo:root) {
    let $metadata := lxp:document-metadata($selection, $scope, $rows, $params)
    let $title := $metadata?title
    let $translation-title := $metadata?translation-title
    let $credit := $metadata?credit
    let $header := lxp:running-header($credit, $metadata?date, boolean($params?include-source))
    let $url := $metadata?url
    let $bookmarks := lxp:bookmarks($selection?source/tei:text/tei:body/tei:div, $rows?segment)
    let $batch-size := 3000
    return
        <fo:root font-family="TLS Latin, TLS Han A, TLS Han B">
            <fo:layout-master-set>
                <fo:simple-page-master master-name="export" page-width="210mm" page-height="297mm" margin="18mm">
                    <fo:region-body margin-top="14mm" margin-bottom="10mm"/>
                    <fo:region-before extent="12mm"/>
                    <fo:region-after extent="7mm"/>
                </fo:simple-page-master>
            </fo:layout-master-set>
            {if (exists($bookmarks)) then <fo:bookmark-tree>{$bookmarks}</fo:bookmark-tree> else ()}
            {for $start in 1 to count($rows)
             where ($start - 1) mod $batch-size = 0
             return
                <fo:page-sequence master-reference="export" force-page-count="no-force">
                    {$header}
                    <fo:static-content flow-name="xsl-region-after">
                        <fo:block text-align="end" font-size="9pt"><fo:page-number/></fo:block>
                    </fo:static-content>
                    <fo:flow flow-name="xsl-region-body" font-size="10pt" line-height="1.4">
                        {if ($start = 1) then (
                            <fo:block font-size="18pt" font-weight="bold" space-after="8pt">{lxp:pdf-text($title)}</fo:block>,
                            if ($translation-title) then <fo:block>{lxp:pdf-text($translation-title)}</fo:block> else (),
                            if ($credit) then <fo:block>{lxp:pdf-text("Translation by " || $credit)}</fo:block> else (),
                            <fo:block font-size="14pt" font-weight="bold" space-before="8pt">{lxp:pdf-text($scope?label)}</fo:block>,
                            <fo:block space-after="10pt">
                                <fo:basic-link color="#174b85" external-destination="url('{$url}')">Source at TLS</fo:basic-link>
                            </fo:block>
                        ) else ()}
                        {lxp:pdf-body(subsequence($rows, $start, $batch-size), $params)}
                    </fo:flow>
                </fo:page-sequence>
            }
        </fo:root>
};

declare function lxp:pdf-cmap-error($trace as xs:string*) as xs:boolean {
    (: HotSpot can omit the stack and message when the same bounds error repeats. :)
    deep-equal($trace, "Caused by: java.lang.ArrayIndexOutOfBoundsException") or
    (exists($trace[contains(., "ArrayIndexOutOfBoundsException")]) and
     exists($trace[contains(., "org.apache.fop.pdf.PDFToUnicodeCMap$ToUnicodeCMapBuilder.writeBFCharEntries")]))
};

declare function lxp:pdf-unicode-fallback($document as element(fo:root), $keep as xs:integer) as node() {
    let $retained :=
        if ($keep = 0) then ""
        else codepoints-to-string(subsequence(distinct-values(
            for $run in $document//fo:inline[@font-family = "TLS Han B"]
            return string-to-codepoints($run)[. gt 65535]
        ), 1, $keep))
    return transform:transform($document, doc($config:app-root || "/modules/lib/pdf-unicode-fallback.xsl"),
        <parameters><param name="retained" value="{$retained}"/></parameters>)
};

declare function lxp:render-pdf($render as function(*), $document as element(fo:root), $fop as element(), $keep as xs:integer?) as xs:base64Binary {
    try {
        let $layout := if (exists($keep)) then lxp:pdf-unicode-fallback($document, $keep) else $document
        return $render($layout, "application/pdf", (), $fop)
    } catch * {
        if (lxp:pdf-cmap-error($exerr:java-stack-trace) and (empty($keep) or $keep gt 0) and
            exists($document//text()[matches(., "[&#x10000;-&#x10FFFF;]")])) then (
            util:log("warn", "Retrying translation PDF with Unicode placeholders after a FOP font-map error."),
            (: Two UTF-16 units per supplementary glyph, plus FOP's default
             : entries. Keep the first pass below the 100-entry block boundary. :)
            lxp:render-pdf($render, $document, $fop, if (empty($keep)) then 48 else 0)
        ) else (
            util:log("error", "Translation PDF generation failed: " || $err:description),
            error(xs:QName("lxp:renderer"), "The server could not generate the PDF. Try again or select a smaller section.")
        )
    }
};

declare function lxp:pdf($document as element(fo:root), $fonts as element()?) as xs:base64Binary {
    let $render := function-lookup(QName("http://exist-db.org/xquery/xslfo", "render"), 4)
    return
        if (empty($render) or
            not(every $font in ($fonts/@latin, $fonts/@han-a, $fonts/@han-b)
                satisfies starts-with($font, "file:/")) or
            count(($fonts/@latin, $fonts/@han-a, $fonts/@han-b)) != 3) then
            error(xs:QName("lxp:renderer"), "PDF export is unavailable. The server PDF renderer or its fonts are unconfigured.")
        else
            let $fop :=
                <fop version="1.0">
                    <strict-configuration>true</strict-configuration>
                    <use-cache>false</use-cache>
                    <renderers><renderer mime="application/pdf"><fonts>{
                        for $name in ("latin", "han-a", "han-b")
                        let $family := map { "latin": "TLS Latin", "han-a": "TLS Han A", "han-b": "TLS Han B" }($name)
                        return <font embed-url="{$fonts/@*[local-name() = $name]}" simulate-style="true">
                            <font-triplet name="{$family}" style="normal" weight="normal"/>
                            <font-triplet name="{$family}" style="normal" weight="bold"/>
                        </font>
                    }</fonts></renderer></renderers>
                </fop>
            return lxp:render-pdf($render, $document, $fop, ())
};

declare function lxp:export($params as map(*)) as empty-sequence() {
    response:set-header("Cache-Control", "private, no-store"),
    let $format := ($params?format, "pdf")[1]
    return try {
        if (sm:id()//sm:real/sm:username = "guest") then
            error(xs:QName("lxp:unauthenticated"), "Sign in to download a translation.")
        else if (not(lu:can-create-translation-file())) then
            error(xs:QName("lxp:forbidden"), "Translation downloads require TLS membership.")
        else if (not($format = ("pdf", "docx"))) then
            error(xs:QName("lxp:invalid"), "Choose PDF or DOCX as the export format.")
        else
            let $selection := lxp:selection(string($params?textid), string($params?trid))
            let $scope := lxp:scope($selection?source/tei:text/tei:body, $params)
            return (
                lxp:check-size($scope, lxp:segment-limit()),
                let $rows := lxp:rows($scope, $selection?translation, $params)
                return if (empty($rows)) then
                    error(xs:QName("lxp:empty"), "There is no translation in this scope. Choose another scope or include Chinese text.")
                else
                    let $file :=
                        if ($format = "docx") then
                            docx:render(lxp:document-metadata($selection, $scope, $rows, $params), $rows, $params,
                                upper-case(substring($lxp:commentary-background, 2)))
                        else lxp:pdf(lxp:pdf-document($selection, $scope, $rows, $params), $config:get-config//repo:export-pdf)
                    let $media-type := if ($format = "docx") then $docx:mime else "application/pdf"
                    let $filename := replace(string-join(($params?textid, $params?trid, $params?scope, $scope?file-part), "-"), "[^A-Za-z0-9_.\-]", "_") || "." || $format
                    return (
                        response:set-header("Content-Disposition", 'attachment; filename="' || $filename || '"'),
                        response:stream-binary($file, $media-type, ())
                    )
            )
    } catch lxp:invalid { lxp:response-error(400, $err:description) }
      catch lxp:unauthenticated { lxp:response-error(401, $err:description) }
      catch lxp:forbidden { lxp:response-error(403, $err:description) }
      catch lxp:missing { lxp:response-error(404, $err:description) }
      catch lxp:empty | lxp:too-large { lxp:response-error(422, $err:description) }
      catch lxp:renderer { lxp:response-error(503, $err:description) }
      catch * {
          util:log("error", "Translation export failed: " || $err:description),
          lxp:response-error(500, "The translation could not be exported.")
      }
};

declare function lxp:response-error($status as xs:integer, $message as xs:string) as empty-sequence() {
    response:set-status-code($status),
    response:stream-binary(util:string-to-binary($message), "text/plain; charset=UTF-8", ())
};
