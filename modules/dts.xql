xquery version "3.1";

import module namespace dts="http://hxwd.org/lib/dts" at "lib/dts.xqm";

declare namespace request="http://exist-db.org/xquery/request";
declare namespace response="http://exist-db.org/xquery/response";
declare namespace util="http://exist-db.org/xquery/util";

let $url := request:get-attribute("hxwd.dts.url")
let $endpoint := request:get-attribute("hxwd.dts.endpoint")
let $base := replace($url, "(/api/dts)(/.*)?$", "$1")
let $params := map:merge(
    for $name in ("id", "page", "nav", "resource", "ref", "start", "end", "down", "tree", "mediaType")
    let $values := request:get-parameter($name, ())
    where exists($values)
    return map:entry($name, $values)
)
let $result :=
    if (empty($endpoint)) then dts:error(404, "DTS endpoint not found.")
    else if (not(request:get-method() = ("GET", "HEAD", "OPTIONS"))) then dts:error(405, "Use GET.")
    else if (request:get-method() = "OPTIONS") then map {"status": 204}
    else if (some $name in map:keys($params) satisfies count($params($name)) gt 1) then
        dts:error(400, "Repeated query parameter.")
    else switch ($endpoint)
        case "entry" return dts:entry($base)
        case "collection" return dts:collection($base, $params)
        case "navigation" return dts:passage($base, $params, true())
        case "document" return dts:passage($base, $params, false())
        default return dts:error(404, "DTS endpoint not found.")
let $type := if ($result?body instance of element()) then $dts:tei else "application/ld+json"
return (
    response:set-status-code($result?status),
    response:set-header("Access-Control-Allow-Origin", "*"),
    response:set-header("Access-Control-Allow-Methods", "GET, HEAD, OPTIONS"),
    if ($result?status = 405) then response:set-header("Allow", "GET, HEAD, OPTIONS") else (),
    if ($result?link) then response:set-header("Link", "<" || $result?link || '>; rel="collection"') else (),
    if ($result?status = 204) then ()
    else (
        util:declare-option("exist:serialize", "method=" ||
            (if ($result?body instance of element()) then "xml" else "json") || " indent=no media-type=" || $type),
        if (request:get-method() = "HEAD") then () else $result?body
    )
)
