class Integrations::GoogleTranslate::LanguageNormalizer
  SUPPORTED_LANGUAGE_CODES = %w[
    ab
    ace
    ach
    af
    ak
    sq
    am
    ar
    hy
    as
    awa
    ay
    az
    ban
    bal
    ba
    bbc
    bem
    be
    bew
    bho
    bik
    bn
    bs
    br
    bg
    bua
    ca
    ceb
    zh-CN
    zh-TW
    co
    hr
    cs
    da
    dv
    doi
    nl
    en
    eo
    et
    ee
    fil
    fi
    fr
    fy
    gl
    ka
    de
    el
    gn
    gu
    ht
    ha
    haw
    he
    hi
    hmn
    hu
    is
    ig
    ilo
    id
    ga
    it
    ja
    jv
    kn
    kk
    km
    rw
    gom
    ko
    kri
    ku
    ckb
    ky
    lo
    la
    lv
    ln
    lt
    lg
    lb
    mk
    mai
    mg
    ms
    ml
    mt
    mi
    mr
    mni-Mtei
    lus
    mn
    my
    ne
    no
    ny
    or
    om
    ps
    fa
    pl
    pt
    pt-BR
    pt-PT
    pa
    qu
    ro
    ru
    sm
    sa
    gd
    nso
    sr
    st
    sn
    sd
    si
    sk
    sl
    so
    es
    su
    sw
    sv
    tg
    ta
    tt
    te
    th
    ti
    ts
    tr
    tk
    uk
    ur
    ug
    uz
    vi
    cy
    xh
    yi
    yo
    yue
    zu
  ].freeze

  LANGUAGE_ALIASES = {
    'in' => 'id',
    'iw' => 'he',
    'jw' => 'jv',
    'nb' => 'no',
    'nn' => 'no',
    'sh' => 'sr',
    'tl' => 'fil',
    'zh' => 'zh-CN',
    'zh-HK' => 'zh-TW',
    'zh-MO' => 'zh-TW'
  }.freeze

  def self.normalize(code)
    formatted = format_code(code)
    return nil if formatted.blank?
    return formatted if SUPPORTED_LANGUAGE_CODES.include?(formatted)

    aliased = LANGUAGE_ALIASES[formatted]
    return aliased if aliased && SUPPORTED_LANGUAGE_CODES.include?(aliased)

    base_language = formatted.split('-').first
    return base_language if SUPPORTED_LANGUAGE_CODES.include?(base_language)

    nil
  end

  def self.format_code(code)
    language, *subtags = code.to_s.strip.tr('_', '-').split('-')
    return nil if language.blank?

    [language.downcase, *subtags.map { |subtag| format_subtag(subtag) }].join('-')
  end
  private_class_method :format_code

  def self.format_subtag(subtag)
    subtag.length == 2 ? subtag.upcase : subtag.capitalize
  end
  private_class_method :format_subtag
end
