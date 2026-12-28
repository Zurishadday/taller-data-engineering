# tendalia-fuentes

Lo que mandan las fuentes de Tendalia, para practicar en el curso de Data Engineering de Bootcamp4work.
Tendalia es un negocio de lavanderías inventado: todos los datos son de mentira.

- `caja.sh` y `caja/`: la base de datos de la caja, que se enciende dentro de tu taller, y sus archivos de cada día.
- `maquinas/`: lo que reportan las lavadoras y secadoras.
- `api.sh` y `api.py`: la API que entrega esas lavadas dentro de tu taller.
- `hojas/`: hojas de cálculo que alguien llena a mano.

La API se maneja desde tu proyecto con `bash ../tendalia-fuentes/api.sh` y una de estas órdenes: `enciende`, `apaga`, `estado`, `llave si`, `llave no`, `falla caida`, `falla limite`, `falla error`, `falla lenta`, `falla corte 3` o `normal` (quita las fallas).

La contraseña que usa `caja.sh` (`solo-lectura`) y la llave que usa `api.sh` (`llave-de-practica`) son de práctica: abren solo estos datos inventados, dentro de tu taller.
