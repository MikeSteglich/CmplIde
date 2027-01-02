# start | Primeros pasos

Con Cmpl Studio escribe y resuelve modelos de optimización en el lenguaje CMPL.

- **Crear o abrir un modelo:** «Nuevo» crea un modelo vacío, «Abrir» carga uno existente.
- **Escribir el modelo:** Mientras escribe, el editor propone palabras y nombres adecuados.
- **Resolver:** F5 o «Resolver» inicia el cálculo. El resultado aparece abajo.

Un modelo completo:

```run 1800
var:
    x[1..2]: real[0..];

obj:
    profit: 30*x[1] + 20*x[2] -> max;

con:
    machine: 2*x[1] + x[2] <= 100;
    staff:   x[1] + x[2] <= 80;
```

Consta de variables (`var`), una función objetivo (`obj`) y restricciones (`con`). Más información en [Estructura de un modelo](#model).

**F1** abre esta ayuda. Si el cursor está en el modelo sobre una palabra de CMPL, por ejemplo `sum`, aparece directamente el tema correspondiente.

# files | Modelos, carpetas y paquetes

- **Abrir** muestra un modelo con los archivos que le pertenecen. **Abrir una carpeta** muestra todos los modelos de la carpeta.
- **Los archivos de un modelo** los nombra el propio modelo: con `%data`, `%xlsdata` o `%include`. Si falta un archivo, está marcado a la izquierda. Con un clic lo crea o lo carga.
- **Una carpeta por modelo:** Todos los archivos de un modelo deben estar en su carpeta.
- **Paquete CMPL** (`.cmplz`): un solo archivo con el modelo y todos sus archivos. Se crea con «Guardar como» y es fácil de compartir.
- **Exportar** escribe el archivo actual o todos los archivos en otro lugar.
- **Eliminar:** Clic derecho en un archivo de la lista, pulsación larga en la tableta, o menú «Archivo». En un modelo, usted elige qué archivos asociados se eliminan con él. En el ordenador van a la papelera; en el navegador se eliminan definitivamente.

## Tipos de archivos

| `.cmpl` | Modelo |
| `.cdat` | Datos en forma de texto, véase [CmplData](#cdat) |
| `.xdat` | Conexión con un archivo de Excel, véase [Excel](#excel) |
| `.xlsx` | Archivo de Excel |
| `.cmplz` | Paquete CMPL |

# web | Cmpl Studio en el navegador

La versión web funciona como la aplicación. Estos puntos son diferentes:

- **Cálculo:** El modelo se resuelve siempre en el servidor CMPL del que procede la página, con HiGHS o SCIP. La primera vez, la página pide su clave API y la guarda en este navegador.
- **Sus archivos** permanecen en su ordenador. Al servidor solo se envían el modelo y sus datos, nunca los archivos de Excel.
- **Abrir:** Una página no puede encontrar por sí misma los demás archivos de un modelo. Abra un paquete CMPL o la carpeta entera, o arrastre los archivos a la ventana.
- **Teclas:** El navegador se reserva algunas teclas. Todas las funciones están también en el menú.

## Guardar

| Chrome, Edge | «Guardar» escribe en el archivo, el paquete o la carpeta abiertos |
| Safari, Firefox, iPad | «Guardar» descarga el archivo modificado o el paquete entero |

- **En Safari y Firefox**, lo más sencillo es un paquete CMPL: cada vez que guarda, obtiene un solo archivo con todo. La descarga más reciente es la versión actual.
- **Copia en el navegador:** Todos los navegadores conservan los archivos también en su propio almacenamiento. Si borra los datos del sitio web, esta copia se pierde.

# solve | Resolver y resultados

- **Resolver (F5)** usa el modelo tal como está en la ventana, aunque todavía no esté guardado.
- **Comprobar el modelo (F7)** solo busca errores de escritura.
- **Cancelar (F6)** detiene el cálculo.

## Resultados

- **Solución:** valor de la función objetivo, variables y restricciones. Las tablas se pueden copiar y pegar en Excel.
- **Mensajes:** errores y advertencias. Un clic lleva a la línea del modelo.
- **Salida:** texto de CMPL y del solver, también el de `echo`.

En pantallas pequeñas, la flecha de la derecha muestra los resultados en toda la altura, un segundo clic recupera el modelo. Del mismo modo, la flecha de la derecha sobre el modelo o los datos amplía esta zona. Al resolver, los resultados vuelven a aparecer.

## Columnas

| Valor | Valor de la variable o del lado izquierdo de una restricción |
| Límite inferior y superior | intervalo permitido |
| Valor marginal | Variación de la función objetivo si el límite aumenta en una unidad. En las variables son los costes reducidos. Los modelos con variables enteras no tienen valores marginales. |

# model | Estructura de un modelo

Un modelo consta de secciones. Cada instrucción termina con un punto y coma.

| `par:` | Parámetros, es decir, valores dados y conjuntos |
| `var:` | Variables de decisión |
| `obj:` | Función objetivo, con `-> max` o `-> min` |
| `con:` | Restricciones |

```run 1800
par:
    products := set("P1", "P2");
    c[products] := (30, 20);
    a[products] := (2, 1);

var:
    x[products]: real[0..];

obj:
    profit: sum{ j in products: c[j] * x[j] } -> max;

con:
    machine: sum{ j in products: a[j] * x[j] } <= 100;
    staff:   sum{ j in products: x[j] } <= 80;
```

- **Asignación:** `:=` asigna un valor. Los dos puntos dan un nombre a funciones objetivo y restricciones.
- **Comentarios:** `#` o `//` hasta el final de la línea, `/* ... */` en varias líneas.
- **Los ajustes** empiezan con `%` al principio de una línea, por ejemplo `%solver scip`.

## Variables

| `x: real;` | real, como mínimo 0 |
| `x: real[..];` | real, sin límites |
| `x: real[0..100];` | real, de 0 a 100 |
| `x: integer[0..10];` | entera, de 0 a 10 |
| `x: binary;` | 0 o 1 |

# sets | Conjuntos y parámetros

| `1..5` | números enteros de 1 a 5 |
| `1(2)9` | 1, 3, 5, 7, 9 |
| `set("a", "b", "c")` | conjunto de textos |
| `set([1,2], [1,3])` | conjunto de pares |

```
par:
    n := 3;
    items := 1..n;
    price[items] := (10, 20, 15);
    a[1..2, items] := ((8, 15, 12), (15, 10, 8));
```

## Combinar conjuntos

| `s + t` | Unión |
| `s * t` | Intersección |
| `s - t` | Diferencia |
| `len(s)` | Número de elementos |
| `defset(a)` | Conjunto de índices de la matriz `a` |

Para grandes cantidades de datos es mejor un archivo aparte, véase [CmplData](#cdat) y [Excel](#excel).

# loops | Sumas, bucles y condiciones

Un bloque entre llaves repite lo que sigue a los dos puntos.

| `sum{ i in S: x[i] }` | Suma sobre todos los elementos de `S` |
| `{ i in S: x[i] <= 5; }` | una restricción por elemento |
| `{ i in S, j in D: ... }` | todas las combinaciones |
| `{ i in S, i <> 2: ... }` | solo los elementos que cumplen la condición |
| `max{ i in S: a[i] }` | valor más grande, igualmente `min` |

```
con:
    { i in plants: supply[i]: sum{ j in centres: x[i,j] } <= s[i]; }
    { j in centres: demand[j]: sum{ i in plants: x[i,j] } = d[j]; }
```

## Distinción de casos

```
par:
    { a > b: m := a; | default: m := b; }
```

Con `echo("Text", a);` muestra valores. Aparecen en «Salida».

# logic | Modelos lógicos y no lineales

## Restricciones lógicas

`&&` significa y, `||` o, `!` no. CMPL transforma estas restricciones con variables binarias.

```run 100
var:
    x, y: real[0..100];

obj:
    x - y -> max;

con:
    x <= 20 || y <= 5;
```

Dé siempre a estas variables un límite inferior y uno superior. Sin límites, el resultado puede ser incorrecto, y CMPL muestra una advertencia.

## Modelos cuadráticos y no lineales

Los productos, los cocientes, las potencias y las funciones como `sqrt`, `exp`, `ln` o `sin` también son posibles con variables. En ese caso, CMPL elige el solver SCIP. A partir de la versión 14, Gurobi también puede resolver modelos no lineales. Para ello, elíjalo con `%solver gurobi`.

```run 4
var:
    x, y: real[0..10];

obj:
    x*y -> max;

con:
    x + y <= 4;
```

Unos límites ajustados para las variables ayudan mucho al solver.

# cdat | CmplData

Un archivo CmplData (`.cdat`) contiene conjuntos y parámetros. Así el modelo no cambia cuando cambian los datos.

```
products set < P1 P2 P3 >
machines set < 1..2 >

c[products] < 75 80 50 >
b[machines] < 1000 1000 >
a[machines, products] <
    8 15 12
   15 10  8 >
```

El modelo los lee en su primera línea:

```
%data production.cdat
```

Sin nombre de archivo, `%data` lee el archivo con el nombre del modelo. Para leer solo algunos elementos: `%data production.cdat : products set, c[products]`.

- **Tabla o texto:** La vista se cambia arriba a la derecha. Ambas muestran el mismo archivo.
- **Pegar desde Excel:** Las celdas copiadas se pueden pegar en la tabla.
- **Conjuntos y parámetros nuevos:** con + elige el tipo y los conjuntos. Si pega allí valores de Excel, la aplicación propone conjuntos que encajan.
- **Solo unos pocos valores:** `a[S,D] = 0 indices < 1 2 5 >` pone el valor para 1, 2 en 5 y todos los demás en 0.

# excel | Datos de Excel

Un archivo XlsData (`.xdat`) conecta el modelo con un archivo de Excel. El modelo lo lee con `%xlsdata`:

```
%xlsdata transport.xdat
```

En el formulario de la izquierda indica qué celdas se leen y se escriben:

- **Archivo de Excel:** en la lista de arriba del formulario elige un archivo de la carpeta, crea uno nuevo o carga uno de otro lugar.
- **Entrada:** conjuntos y parámetros, por ejemplo `S set` o `a[S]`
- **Salida:** resultados, por ejemplo `x[S,D].activity`

Añada una entrada con +: elija el tipo, escriba el nombre y arrastre el ratón sobre las celdas de la hoja de la derecha. La dimensión de un conjunto resulta de las celdas; para parámetros y resultados, la aplicación propone conjuntos que encajan. Un conjunto debe estar antes de los parámetros que lo usan.

- Después de resolver, los resultados están en las celdas. El archivo de Excel solo cambia al guardar.
- Las celdas con fórmulas no se sobrescriben.
- No hace falta que Excel esté instalado. Cierre el archivo en Excel antes de guardar aquí.

# solvers | Solvers y servidor CMPL

HiGHS y SCIP forman parte de CMPL. Si no se indica nada, CMPL usa HiGHS para modelos lineales y SCIP para modelos cuadráticos y no lineales.

Otro solver se elige arriba, junto a «Resolver», o en el modelo. La elección de arriba tiene prioridad.

| `%solver scip` | Elegir el solver |
| `%opt highs time_limit=60` | calcular como máximo 60 segundos |
| `%opt highs mip_rel_gap=0.01` | terminar cuando la solución esté como máximo a un 1 % del óptimo |
| `%display nonZeros` | mostrar solo los valores distintos de 0 |

- **Otros solvers:** CBC, GLPK, CPLEX y Gurobi se configuran en los ajustes si están instalados en el ordenador. En la versión web no es posible.
- **Servidor CMPL:** En los ajustes puede elegir que calcule un servidor. Para ello necesita su dirección y una clave API. La versión web siempre calcula en el servidor.

# apart | CMPL y pyCMPL por separado

Cmpl Studio incluye CMPL y los solvers, no tiene que instalar nada más. Para la línea de comandos y para Python hay dos paquetes aparte:

- **CMPL** resuelve modelos con el comando `cmpl` en un terminal o en scripts: [github.com/MikeSteglich/Cmpl2](https://github.com/MikeSteglich/Cmpl2)
- **pyCMPL** conecta Python con CMPL. Se instala con `pip` e incluye CMPL: [github.com/MikeSteglich/pyCmpl](https://github.com/MikeSteglich/pyCmpl)

Los modelos, CmplData y XlsData son iguales en todas partes. Solo Cmpl Studio puede leer un paquete CMPL (`.cmplz`); para los demás programas, exporte los archivos por separado.

# errors | Errores frecuentes

- **«symbol is not defined»:** Un nombre no es conocido. Compruebe la ortografía, también las mayúsculas y minúsculas. Un parámetro debe definirse antes de usarlo.
- **«syntax error»:** A menudo falta un punto y coma o un paréntesis en la línea anterior.
- **Sin solución factible (infeasible):** Las restricciones se contradicen. Desactive algunas con `#` hasta encontrar la causa.
- **No acotado (unbounded):** La función objetivo puede mejorar sin límite. Normalmente falta una restricción o un límite.
- **El cálculo tarda demasiado:** Fije un límite de tiempo o acepte una pequeña distancia al óptimo, véase [Solvers](#solvers).
- **Advertencia sobre variables sin límites:** Dé límites a las variables de las restricciones lógicas, véase [Modelos lógicos](#logic).

# keys | Atajos de teclado

En Mac se usa Cmd, en Windows y Linux Ctrl.

| F1 | Ayuda rápida |
| F5 | Resolver |
| F6 | Cancelar |
| F7 | Comprobar el modelo |
| Cmd/Ctrl + O | Abrir, con Mayús una carpeta |
| Cmd/Ctrl + S | Guardar, con Mayús «Guardar como» |
| Cmd/Ctrl + Alt + S | Guardar todo |
| Cmd/Ctrl + F | Buscar |
| Cmd/Ctrl + L | Ir a la línea |
| Cmd/Ctrl + B | Mostrar y ocultar la barra lateral |
| Cmd/Ctrl + E | Ampliar los resultados, mostrar de nuevo el modelo |
| Cmd/Ctrl + Mayús + E | Ampliar el modelo o los datos, mostrar de nuevo los resultados |
| Cmd/Ctrl + más, menos, 0 | Ampliar, reducir, tamaño real |
| Cmd/Ctrl + coma | Ajustes |
