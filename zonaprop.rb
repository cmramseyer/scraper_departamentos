# frozen_string_literal: true

require 'dotenv'
require 'net/http'
require 'nokogiri'
require 'open-uri'
require 'pg'

module Zonaprop
  URL = 'https://www.zonaprop.com.ar/departamentos-alquiler-rosario-hasta-1-habitacion-hasta-2-ambientes-orden-publicado-descendente.html'
  Aviso = Struct.new(:id, :direccion, :precio, :expensas, :features, :url) do
    def mensaje
      [direccion, precio, expensas, features, url].compact.join("\n")
    end
  end

  module_function

  def texto(nodo)
    valor = nodo&.text.to_s.split.join(' ')
    valor unless valor.empty?
  end

  def extraer(html)
    doc = Nokogiri::HTML(html)
    tarjetas = doc.css('[data-qa="posting PROPERTY"]')
    raise 'Sin publicaciones: revisar la respuesta y los selectores de Zonaprop' if tarjetas.empty?

    avisos = tarjetas.filter_map do |tarjeta|
      id = tarjeta['data-id']
      ruta = tarjeta['data-to-posting'] || tarjeta.at_css('a[href*="/propiedades/"]')&.[]('href')
      ubicacion = tarjeta.at_css('[data-qa="POSTING_CARD_LOCATION"]')
      direccion = [texto(ubicacion&.previous_element), texto(ubicacion)].compact.join(', ')
      precio = texto(tarjeta.at_css('[data-qa="POSTING_CARD_PRICE"]'))
      expensas = texto(tarjeta.at_css('[data-qa="expensas"]'))
      detalles = tarjeta.at_css('[data-qa="POSTING_CARD_FEATURES"]')
      features = detalles&.children&.filter_map { |nodo| texto(nodo) }&.join(' · ')

      unless id&.match?(/\A\d+\z/) && ruta && precio && !direccion.empty?
        warn 'Se omitió una publicación incompleta'
        next
      end

      enlace = URI.join(URL, ruta)
      unless enlace.is_a?(URI::HTTPS) && enlace.host == 'www.zonaprop.com.ar' &&
             enlace.port == 443 && !enlace.userinfo && enlace.path.start_with?('/propiedades/')
        warn "Enlace inválido para el aviso #{id}"
        next
      end
      enlace.query = enlace.fragment = nil
      Aviso.new(id, direccion, precio, expensas, features, enlace.to_s)
    rescue URI::Error
      warn "Enlace inválido para el aviso #{id}"
      nil
    end
    raise 'Ninguna publicación válida' if avisos.empty?

    avisos.uniq(&:id)
  end

  def descargar
    URI.open(URL, open_timeout: 30, read_timeout: 30) { |respuesta| extraer(respuesta) }
  end

  def notificar(aviso)
    uri = URI("https://api.telegram.org/bot#{ENV.fetch('TELEGRAM_TOKEN')}/sendMessage")
    respuesta = Net::HTTP.post_form(uri, chat_id: ENV.fetch('TELEGRAM_CHAT_ID'), text: aviso.mensaje)
    raise "Telegram respondió HTTP #{respuesta.code}" unless respuesta.is_a?(Net::HTTPSuccess)
  end

  def guardar(conn, avisos)
    conn.exec <<~SQL
      CREATE TABLE IF NOT EXISTS zonaprop_departamentos (
        anuncio_id TEXT PRIMARY KEY,
        direccion TEXT NOT NULL,
        precio TEXT NOT NULL,
        expensas TEXT,
        features TEXT,
        url TEXT NOT NULL,
        fecha TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
      )
    SQL
    avisos.count do |aviso|
      conn.transaction do |db|
        resultado = db.exec_params(<<~SQL, aviso.to_a)
          INSERT INTO zonaprop_departamentos (anuncio_id, direccion, precio, expensas, features, url)
          VALUES ($1, $2, $3, $4, $5, $6)
          ON CONFLICT (anuncio_id) DO NOTHING
          RETURNING anuncio_id
        SQL
        next false if resultado.ntuples.zero?

        yield aviso
        true
      end
    end
  end

  def ejecutar(dry_run:)
    avisos = descargar
    puts "Publicaciones únicas: #{avisos.size}"
    if dry_run
      avisos.each { |aviso| puts "\n#{aviso.mensaje}" }
      return
    end

    Dotenv.load(File.join(__dir__, '.env'))
    config = { dbname: ENV.fetch('DB_NAME'), user: ENV.fetch('DB_USER'),
               password: ENV.fetch('DB_PASS'), host: ENV.fetch('DB_HOST'),
               port: ENV.fetch('DB_PORT'), connect_timeout: 10 }
    PG.connect(config) do |conn|
      primera = true
      nuevas = guardar(conn, avisos) do |aviso|
        sleep 1 unless primera
        notificar(aviso)
        primera = false
      end
      puts "Nuevas publicaciones notificadas: #{nuevas}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort 'Uso: ruby zonaprop.rb [--dry-run]' unless [[], ['--dry-run']].include?(ARGV)
  begin
    Zonaprop.ejecutar(dry_run: ARGV.include?('--dry-run'))
  rescue OpenURI::HTTPError => e
    abort "Zonaprop respondió HTTP #{e.io.status.first}. No se procesaron avisos."
  rescue PG::Error => e
    abort "Error de PostgreSQL: #{e.class} (#{e.message.lines.first.strip})"
  rescue StandardError => e
    abort "Error: #{e.class}: #{e.message.gsub(/bot\d+:[\w-]+/, 'bot[oculto]')}"
  end
end
