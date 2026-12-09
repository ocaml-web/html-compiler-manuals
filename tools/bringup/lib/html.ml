open Soup

(* Decode [path] once, with the given encoding. The signals go straight to
   Lambda Soup: re-parsing the serialized UTF-8 with [Soup.parse] would let
   the page's own <meta charset> decode it a second time, turning "∣" into
   "âˆ£". *)
let read encoding path =
  let decoder = match encoding with
    | Version_config.Utf_8 -> Markup.Encoding.utf_8
    | Version_config.Us_ascii -> Markup.Encoding.us_ascii
    | Version_config.Iso_8859_1 -> Markup.Encoding.iso_8859_1 in
  Markup.string (Fs.read_file path)
  |> Markup.parse_html ~encoding:decoder
  |> Markup.signals
  |> Soup.from_signals

let exists node selector = node $$ selector |> to_list <> []

(* Values of every [id] attribute and every [a name] attribute. *)
let anchors soup =
  (soup $$ "*[id]" |> to_list |> List.filter_map (Soup.attribute "id")) @
  (soup $$ "a[name]" |> to_list |> List.filter_map (Soup.attribute "name"))
