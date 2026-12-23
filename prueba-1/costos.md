# Estimación mensual de costos (AWS)

[Ver el diagrama](diagrama.png) · [Ver descripción de arquitectura](descripcion.md)

A precios de lista en `us-east-1`, la arquitectura base cuesta **USD 272,39/mes**. Con el doble de tráfico sube a **USD 340,59/mes** (+25 %), y para bajar el presupuesto un 30 % propongo una variante de **USD 180,66/mes** resignando redundancia en la salida a Internet.

## Supuestos

- **Región y modalidad:** `us-east-1` (N. Virginia), 730 h/mes, precios On-Demand en USD (sin Free Tier ni descuentos por reserva).
- **Tráfico base:** 1 M de requests HTTPS/mes desde Sudamérica, 100 GB entregados por CloudFront y 100.000 lecturas a S3.
- **Cómputo y red:** ECS Fargate Linux x86 con 2 tareas base (0,5 vCPU / 1 GB) todo el mes + 1 tarea extra la mitad del mes (1.825 h en total, promedio 2,5 tareas), ALB con 1 LCU promedio, 50 GB procesados entre los 2 NAT Gateways y 4 IPv4 públicas (2 del ALB + 2 de los NAT).
- **Bases de datos:** RDS PostgreSQL `db.t4g.medium` Multi-AZ con 50 GB `gp3` (la tarifa Multi-AZ ya incluye el standby y su disco) y DynamoDB On-Demand con 2 M de lecturas (RRU), 500k escrituras (WRU) y 5 GB.

## Desglose por servicio

| Servicio | Cálculo base mensual (USD) | Base | Tráfico 2× |
| --- | --- | ---: | ---: |
| [ECS en Fargate](https://aws.amazon.com/fargate/pricing/) | 1.825 h × (0,5 × 0,04048 + 1 × 0,004445) | 45,05 | 90,10 |
| [ALB](https://aws.amazon.com/elasticloadbalancing/pricing/) | 730 h × 0,0225 + 730 LCU-h × 0,008 | 22,27 | 28,11 |
| [NAT Gateway](https://aws.amazon.com/vpc/pricing/) | 2 × 730 h × 0,045 + 50 GB × 0,045 | 67,95 | 70,20 |
| [IPv4 públicas](https://aws.amazon.com/vpc/pricing/) | 4 × 730 h × 0,005 | 14,60 | 14,60 |
| [RDS PostgreSQL Multi-AZ](https://aws.amazon.com/rds/postgresql/pricing/) | `db.t4g.medium` (730 h × 0,129) + 50 GB gp3 × 0,23 | 105,67 | 105,67 |
| [DynamoDB On-Demand](https://aws.amazon.com/dynamodb/pricing/on-demand/) | 2 M RRU × 0,125 + 0,5 M WRU × 0,625 + 5 GB × 0,25 | 1,81 | 2,38 |
| [CloudFront](https://aws.amazon.com/cloudfront/pricing/pay-as-you-go/) | 100 GB × 0,110 + 1 M HTTPS (Sudamérica) + 2 GB al origen | 13,45 | 26,90 |
| [S3 Standard](https://aws.amazon.com/s3/pricing/) | 2 GB × 0,023 + 100k GET | 0,09 | 0,13 |
| [Route 53](https://aws.amazon.com/route53/pricing/) | 1 zona pública (consultas alias a CloudFront sin cargo) | 0,50 | 0,50 |
| [Transferencias](https://aws.amazon.com/ec2/pricing/on-demand/) | 10 GB a Internet × 0,09 + 10 GB entre AZ hacia RDS × 0,01 | 1,00 | 2,00 |
| [VPC Gateway Endpoint (DynamoDB)](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html) | Sin costo por hora ni por tráfico | **0,00** | **0,00** |
| **Total mensual** | | **272,39** | **340,59** |

> Los certificados públicos de **ACM** no tienen costo. Si además se suman los 3 servicios de [aspectos a mejorar](descripcion.md#aspectos-a-mejorar) (**WAF** USD 8,60 + **Secrets Manager** USD 1,25 + **CloudWatch** USD 5,56), agregarían unos **USD 15,41/mes**.

## ¿Qué cambiaría con un presupuesto 30 % menor?

El tope es **USD 190,67/mes** (hay que ahorrar al menos USD 81,72):

| Cambio | Ahorro mensual (USD) | Trade-off |
| --- | ---: | --- |
| Bajar RDS a `db.t4g.small` Multi-AZ (`0,065/h`) | 46,72 | Baja de 4 a 2 GiB de RAM (menos margen de conexiones y caché). |
| Pasar Fargate a ARM64 (`0,03238/vCPU-h`, `0,00356/GB-h`) | 9,01 | Hay que compilar las imágenes para ARM64 y validar dependencias. |
| Usar 1 solo NAT Gateway compartido entre ambas AZ | 36,00 | Ahorra 1 NAT + 1 IPv4 (menos USD 0,50 de tráfico entre AZ), pero si cae esa AZ el backend queda sin salida externa. |
| **Ahorro total** | **91,73** | **−33,68 % → nuevo total: USD 180,66/mes** |

Se mantienen HTTPS, las subnets privadas y RDS Multi-AZ; solo aceptaría el NAT único si la app tolera perder temporalmente los 2 microservicios externos ante la caída de una zona.

## ¿Qué pasa si se duplica el tráfico?

El costo pasa de USD 272,39 a **USD 340,59/mes** (**+USD 68,20 / +25,04 %**). Duplicar el tráfico **no** duplica el costo porque gran parte es fija por hora:

- **Quedan fijos:** instancia y disco de RDS, horas base de ALB y NAT, IPv4 públicas, zona de Route 53 y almacenamiento en S3/DynamoDB.
- **Se duplican:** tareas de Fargate (5 tareas promedio = 3.650 h), LCUs del ALB (2), tráfico/requests de CloudFront y S3, GB procesados por NAT, transferencias y operaciones de DynamoDB (4 M RRU / 1 M WRU).

**Qué monitorearía primero al escalar:** conexiones simultáneas a PostgreSQL (sumar **RDS Proxy** si se saturan), CPU/IOPS de RDS (escalar la instancia o agregar una *Read Replica* para lecturas) y límites de rate (*429*) en los 2 microservicios externos (agregar caché o *circuit breaker*).

## Referencia regional y AWS Pricing Calculator

- **São Paulo (`sa-east-1`):** un sobrecosto estimado del 35–45 % llevaría el escenario base a **~USD 368–395/mes**.
- **Cómo reproducirlo:** todos los valores corresponden a [AWS Pricing Calculator](https://calculator.aws/) configurando un grupo en **`us-east-1`** con **730 h/mes**, precios **On-Demand** sin Free Tier ni compromisos, y las cantidades detalladas en la tabla base.
