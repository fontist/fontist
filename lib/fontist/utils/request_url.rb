module Fontist
  module Utils
    # A download target carrying per-URL HTTP headers.
    #
    # Resources accept a URL entry in the `url` + `headers` shape and the
    # downloader reads `#url` and `#headers` from it (see
    # Helpers.url_object). Real download requests built by the importer use
    # this value object instead of stringifying the entry.
    RequestUrl = Struct.new(:url, :headers)
  end
end
