# Estimación mensual de la arquitectura

El [diseño de dos zonas](diagrama.png) cuesta **USD 272,39 al mes** a precios de lista. Con el doble de tráfico estimo **USD 340,59**. Para un presupuesto 30 % menor propongo una variante de **USD 180,66** que pierde la redundancia de la salida a Internet.

## Supuestos

- Región `us-east-1`, 730 horas por mes, tarifas On-Demand consultadas el 23/12/2026. Importes en USD, sin impuestos, créditos, descuentos ni franquicias gratuitas. Se redondea cada fila al centavo antes de sumar, con los medios centavos hacia arriba. M equivale a un millón.
- Escenario base con 1 M de solicitudes HTTPS mensuales desde Sudamérica. CloudFront entrega 100 GB a usuarios y envía 2 GB al origen. S3 recibe 100.000 GET por fallos de caché. Se presupone que los archivos ya están publicados.
- Fargate Linux x86 mantiene dos tareas de 0,5 vCPU y 1 GB durante todo el mes y una tercera durante 365 h. Son 1.825 horas de tarea, equivalentes a 2,5 tareas de media. Para el ALB se presupuesta 1 LCU media como margen de capacidad. El consumo real depende de bytes, conexiones y reglas evaluadas.
- Los dos NAT procesan **50 GB en total**, incluidos 10 GB enviados a Internet y 40 GB recibidos. Se estiman otros 10 GB entre tareas y PostgreSQL en distintas AZ. La replicación de RDS Multi-AZ no genera cargos de transferencia.
- Se excluyen el dominio, el soporte de pago, las tarifas de terceros y los backups que excedan el espacio incluido. Se supone que RDS opera dentro de sus créditos de CPU y que las cuatro IPv4 públicas bastan para los dos nodos del ALB y los dos NAT.

## Desglose por servicio

Los enlaces llevan a las tarifas de AWS. La columna 2× aplica los supuestos de escalado indicados más abajo.

| Servicio | Cálculo mensual base en USD | Base | 2× |
| --- | --- | ---: | ---: |
| [ECS en Fargate](https://aws.amazon.com/fargate/pricing/) | 1.825 h × (0,5 × 0,04048 + 1 × 0,004445) | 45,05 | 90,10 |
| [ALB](https://aws.amazon.com/elasticloadbalancing/pricing/) | 730 h × 0,0225 + 730 LCU-h × 0,008 | 22,27 | 28,11 |
| [NAT Gateway](https://aws.amazon.com/vpc/pricing/) | 2 × 730 h × 0,045 + 50 GB × 0,045 | 67,95 | 70,20 |
| [IPv4 públicas](https://aws.amazon.com/vpc/pricing/) | 4 × 730 h × 0,005 | 14,60 | 14,60 |
| [RDS PostgreSQL Multi-AZ](https://aws.amazon.com/rds/postgresql/pricing/) | `db.t4g.medium` a 730 h × 0,129 + 50 GB gp3 × 0,23 | 105,67 | 105,67 |
| [DynamoDB Standard On-Demand](https://aws.amazon.com/dynamodb/pricing/on-demand/) | 2 M RRU × 0,125 + 0,5 M WRU × 0,625 + 5 GB × 0,25 | 1,81 | 2,38 |
| [CloudFront](https://aws.amazon.com/cloudfront/pricing/pay-as-you-go/) | 100 GB × 0,110 + 100 bloques de 10.000 HTTPS × 0,022 + 2 GB × 0,125 | 13,45 | 26,90 |
| [S3 Standard](https://aws.amazon.com/s3/pricing/) | 2 GB × 0,023 + 100 bloques de 1.000 GET × 0,0004 | 0,09 | 0,13 |
| [Route 53](https://aws.amazon.com/route53/pricing/) | 1 zona pública × 0,50 + consultas alias a CloudFront sin cargo | 0,50 | 0,50 |
| [Transferencias](https://aws.amazon.com/ec2/pricing/on-demand/) | 10 GB a Internet × 0,09 + 10 GB [entre AZ hacia o desde RDS](https://aws.amazon.com/rds/pricing/) × 0,01 | 1,00 | 2,00 |
| [VPC Gateway Endpoint para DynamoDB](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html) | Sin cargo por hora, por GB ni por procesamiento NAT | **0,00** | **0,00** |
| **Total mensual** | | **272,39** | **340,59** |

**Adicionales para producción.** Los tres servicios propuestos en la [descripción](descripcion.md#qué-agregaría-para-producción) sumarían unos **USD 15,41/mes** al escenario base. Son [AWS WAF](https://aws.amazon.com/waf/pricing/) (USD 8,60), [AWS Secrets Manager](https://aws.amazon.com/secrets-manager/pricing/) (USD 1,25) y [Amazon CloudWatch](https://aws.amazon.com/cloudwatch/pricing/) (USD 5,56). Los totales de la tabla los excluyen.

El [catálogo regional de RDS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.csv) ya incluye el standby en las tarifas Multi-AZ de instancia y almacenamiento. Los certificados públicos de [ACM](https://aws.amazon.com/certificate-manager/pricing/) usados sin exportar tampoco agregan costo. Las consultas DNS estándar costarían USD 0,40/M si hubiera registros facturables.

**Ubicación y capa gratuita.** El [catálogo de CloudFront](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudFront/current/index.csv) cobra según el punto de entrega. En Estados Unidos los primeros 10 TB cuestan USD 0,085/GB y cada 10.000 solicitudes cuestan USD 0,0075 por HTTP o USD 0,010 por HTTPS. Para esta audiencia se aplican precios de Sudamérica. Si la cuenta conserva su franquicia mensual de 1 TB y 10 M de solicitudes, cubriría el tráfico a usuarios de ambos escenarios. El envío al origen se calcula aparte.

## ¿Qué cambiaría con un presupuesto 30 % menor?

El límite es **0,70 × 272,39 = USD 190,67**. Hay que ahorrar al menos USD 81,72. Aplicaría estos cambios después de una prueba de carga.

| Cambio | Ahorro mensual en USD | Consecuencia |
| --- | ---: | --- |
| Pasar a `db.t4g.small` Multi-AZ a USD 0,065/h y conservar gp3 | 46,72 | La memoria baja de 4 a 2 GiB. Hay menos margen para conexiones y caché. |
| Migrar a Fargate ARM64 con las mismas 1.825 h de tarea | 9,01 | El cómputo baja a USD 36,04 con 0,03238/vCPU-h y 0,00356/GB-h. Hay que recompilar y validar las dependencias nativas. |
| Compartir un NAT entre ambas AZ | 36,00 | Se ahorran 32,85 de NAT y 3,65 de IPv4, menos 0,50 por 25 GB entre AZ a 0,01 por extremo. Si cae la zona del NAT, ambas integraciones quedan sin salida. |
| **Ahorro total** | **91,73** | **33,68 % del costo base** |

El nuevo total es **272,39 − 91,73 = USD 180,66**, con USD 10,01 de margen. Se mantienen HTTPS, las subredes privadas y RDS Multi-AZ. El NAT único es un punto de falla que solo aceptaría si la aplicación puede degradarse temporalmente sin los dos proveedores.

## ¿Qué pasa si se duplica el tráfico?

El costo sube de USD 272,39 a **USD 340,59/mes**, un aumento de **USD 68,20 (+25,04 %)**. Parte de la infraestructura tiene un costo fijo por hora.

- **Se mantienen** la instancia y el disco de RDS, las horas de NAT y ALB, las IPv4, la zona DNS y el almacenamiento de S3 y DynamoDB.
- **Se duplican** las horas de tarea a 3.650 (5 tareas de media) y las LCU a 2. También se duplican el tráfico y las solicitudes de CloudFront, los GET de S3, las transferencias y los GB procesados por NAT. DynamoDB pasa a 4 M RRU y 1 M WRU. Es una hipótesis conservadora de escalado proporcional del backend.

Primero vigilaría las conexiones a PostgreSQL. Si los nuevos contenedores agotan el pool, evaluaría RDS Proxy. Si se saturan CPU o IOPS, separaría lecturas con una réplica de lectura o aumentaría el tamaño de la instancia según el perfil de consultas. Para los dos proveedores mediría latencia y respuestas 429, con caché y un *circuit breaker* por servicio. Estas mejoras no están incluidas en el total.

## Sensibilidad regional y AWS Pricing Calculator

Como análisis de sensibilidad, un aumento global del 35–45 % en São Paulo llevaría el presupuesto a **USD 367,73–394,97/mes**. Este rango simula el efecto sobre el total y requiere validación por servicio. Los precios de CloudFront dependen de la audiencia. Antes de mover la API por latencia o residencia de datos, recalcularía cada servicio regional.

Para reproducir la estimación en [AWS Pricing Calculator](https://calculator.aws/), crear un grupo en `us-east-1` con 730 h, On-Demand y sin compromisos. Usar las cantidades de la columna base y estos ajustes.

1. Cargar Fargate Linux x86 como 2 tareas de 730 h y 1 de 365 h. Elegir RDS PostgreSQL Multi-AZ con un standby, 50 GB gp3 y rendimiento de disco predeterminado.
2. Para el ALB usar 730 LCU-h como referencia de presupuesto, equivalentes a 1 GB/h si predominan los bytes procesados hacia destinos IP. Esta equivalencia sirve para modelar el margen de capacidad del ALB y no agrega tráfico a la CDN. Distribuir 25 GB por NAT y contar las cuatro IPv4 una sola vez.
3. Seleccionar CloudFront de pago por uso en Sudamérica y DynamoDB Standard bajo demanda. Usar las unidades de lectura y escritura ya calculadas. Verificar si la calculadora descuenta franquicias automáticamente al comparar con los importes brutos.
