require 'minitest/autorun'
require_relative '../zonaprop'

class ZonapropTest < Minitest::Test
  TARJETA = <<~HTML
    <div data-qa="posting PROPERTY" data-id="123" data-to-posting="/propiedades/depto-123.html?n_pos=1">
      <h2 data-qa="POSTING_CARD_PRICE">$ 370.000</h2>
      <h2 data-qa="expensas">$ 75.000 Expensas</h2>
      <h3 data-qa="POSTING_CARD_FEATURES"><span>1 amb.</span><span>1 baño</span></h3>
      <div><h4>Laprida 1565</h4><h4 data-qa="POSTING_CARD_LOCATION">Centro, Rosario</h4></div>
    </div>
  HTML

  def test_campos_y_duplicados
    avisos = Zonaprop.extraer(TARJETA * 2)
    assert_equal 1, avisos.length
    assert_equal ['123', 'Laprida 1565, Centro, Rosario', '$ 370.000', '$ 75.000 Expensas',
                  '1 amb. · 1 baño', 'https://www.zonaprop.com.ar/propiedades/depto-123.html'],
                 avisos.first.to_a
  end

  def test_expensas_opcionales_y_enlace_absoluto
    html = TARJETA.sub('data-qa="expensas"', '').sub('/propiedades/', 'https://www.zonaprop.com.ar/propiedades/')
    aviso = Zonaprop.extraer(html).first
    assert_nil aviso.expensas
    assert_equal 'https://www.zonaprop.com.ar/propiedades/depto-123.html', aviso.url
  end

  def test_rechaza_pagina_sin_resultados
    assert_raises(RuntimeError) { Zonaprop.extraer('<title>Just a moment...</title>') }
  end

  def test_omite_enlace_externo
    html = TARJETA.sub('/propiedades/', 'https://example.org/propiedades/')
    capture_io { assert_raises(RuntimeError) { Zonaprop.extraer(html) } }
  end
end
