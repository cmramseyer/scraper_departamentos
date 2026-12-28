# Zonaprop

`zonaprop.rb` consulta la primera página de alquileres de departamentos en Rosario
con hasta un dormitorio y dos ambientes, ordenados por publicación más reciente.
La búsqueda está definida en `Zonaprop::URL`, independientemente de la URL de Argenprop.

Con Ruby y las gemas `nokogiri`, `dotenv` y `pg` instaladas:

```sh
ruby zonaprop.rb --dry-run   # Consulta en vivo, solo imprime los resultados
ruby test/zonaprop_test.rb   # Pruebas locales sin conexión
```

Para guardar y notificar, configura `DB_NAME`, `DB_USER`, `DB_PASS`, `DB_HOST`,
`DB_PORT`, `TELEGRAM_TOKEN` y `TELEGRAM_CHAT_ID` en `.env` junto a `zonaprop.rb`.
Ejecuta `ruby zonaprop.rb`. **La primera ejecución envía un mensaje por cada
aviso de la página**. Las siguientes omiten los identificadores ya registrados
en `zonaprop_departamentos`, incluso si cambió el precio.

Si Telegram devuelve un error, se revierte el registro de ese aviso y se detiene
la ejecución. Se reintentará si el aviso sigue en la primera página al volver a
ejecutar el script. Si el sitio bloquea la descarga o no hay avisos válidos,
el proceso termina con error sin escribir en PostgreSQL.

# Argenprop

`script.sh` sigue ejecutando `departamentos.rb`. Agregar
export RVM_PATH=
export SCRAPER_FOLDER=
a .bashrc
