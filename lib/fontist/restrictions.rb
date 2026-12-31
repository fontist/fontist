module Fontist
  # Known restriction labels a formula may declare (fontist/fontist#218).
  #
  # Formula-level restrictions mark a font version as not preferred when an
  # unrestricted alternative exists (FontistPicker skips restricted formulas
  # unless --version or --allow-restricted asks for them).
  module Restrictions
    TRIAL = "trial".freeze
    NO_COMMERCIAL_USE = "no-commercial-use".freeze
    RESTRICTED_LICENSE = "restricted-license".freeze
    PREVIEW_PRINT = "preview-print".freeze
    EDITABLE = "editable".freeze
    NO_SUBSETTING = "no-subsetting".freeze
    BITMAP_ONLY = "bitmap-only".freeze
  end
end
