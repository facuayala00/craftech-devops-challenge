# Aplicación web en AWS

[Ver el diagrama](diagrama.png) · [Consultar costos](costos.md)

La arquitectura separa la entrega estática del frontend de la ejecución de la API para que el código JavaScript se descargue desde el borde sin consumir cómputo del backend, mientras la API y los datos operan distribuidos en dos zonas de disponibilidad (AZ) de una misma región.

Elegí **`us-east-1` (N. Virginia)** por relación costo-disponibilidad. CloudFront ya entrega activos estáticos desde [puntos de presencia en Buenos Aires y São Paulo](https://aws.amazon.com/cloudfront/features/), aunque cada consulta dinámica viaja al origen. Para usuarios del Cono Sur, evaluaría **`sa-east-1` (São Paulo)** —estimado en un 35–45 % adicional sobre el total— únicamente si mediciones reales de latencia de API o requisitos de residencia de datos lo justifican.

## Del navegador al backend

Route 53 resuelve el dominio con un registro alias a CloudFront. El navegador negocia HTTPS directamente con CloudFront mediante certificados gestionados en AWS Certificate Manager (ACM), y la distribución enruta por camino:

- **`/*`** sirve la aplicación de página única (SPA) en JavaScript desde un bucket privado de Amazon S3 con caché global. CloudFront firma las lecturas con Origin Access Control (OAC), impidiendo el acceso público directo al bucket.
- **`/api/*`** desactiva caché para no mezclar respuestas privadas y reenvía por HTTPS a través del Internet Gateway (IGW) hacia el Application Load Balancer (ALB). El acceso directo al ALB se [restringe a CloudFront](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/restrict-access-to-load-balancer.html) mediante la lista administrada de prefijos y una cabecera secreta de origen.

La VPC `10.0.0.0/16` segmenta el tráfico en tres capas por zona (`10.0.1.0/24` y `10.0.2.0/24` públicas; `10.0.11.0/24` y `10.0.12.0/24` aplicación privada; `10.0.21.0/24` y `10.0.22.0/24` datos privados). Un único ALB público con un nodo por AZ termina TLS, realiza health checks y distribuye por **`HTTP :8000`** hacia las tareas del backend dentro de la red privada.

Elegí **Amazon ECS sobre AWS Fargate** en lugar de EC2 autogestionado o EKS porque elimina la administración de servidores y parches de sistema operativo, evita la sobrecarga operativa de mantener un plano de control Kubernetes para una única aplicación y escala por tarea con Auto Scaling (mínimo 2 tareas, una por AZ) sin IP pública.

## Datos y servicios externos

Para datos transaccionales elegí **Amazon RDS PostgreSQL Multi-AZ** (`db.t4g.medium`) frente a operar PostgreSQL manualmente en EC2 porque delega backups automáticos, parches y failover administrado. Ambas AZ se conectan al mismo endpoint DNS por el puerto `5432`, apuntando al primario en `us-east-1a`, mientras RDS mantiene replicación sincrónica hacia el standby de `us-east-1b`.

Para datos no relacionales (sesiones o consultas clave-valor) elegí **Amazon DynamoDB On-Demand** por su naturaleza serverless, distribuida multi-AZ y sin capacidad preaprovisionada. Las subredes de aplicación acceden vía **VPC Gateway Endpoint**, manteniendo el tráfico dentro de AWS sin cargos por NAT.

Para consumir los **dos microservicios externos** por HTTPS, cada subred de aplicación sale por el **NAT Gateway** público de su propia AZ hacia el IGW, evitando un punto único de falla en el tráfico saliente.

## Cobertura de requisitos

| Requisito | Solución | Por qué se eligió |
| --- | --- | --- |
| Cargas variables | ECS Fargate Auto Scaling + DynamoDB On-Demand + CloudFront | Escalan sin aprovisionar servidores fijos. |
| Alta disponibilidad | 2 AZ, ALB multi-AZ, 2 NAT Gateways, RDS Multi-AZ | Elimina puntos únicos de falla por zona. |
| Frontend JavaScript | S3 privado (OAC) + CloudFront | Entrega global sin administrar servidores web. |
| DB relacional y NoSQL | RDS PostgreSQL Multi-AZ + DynamoDB | Consistencia ACID y baja latencia clave-valor. |
| 2 microservicios externos | Salida HTTPS por NAT local → IGW | Mantiene privado el backend y redundante el egress. |
| Soluciones distribuidas | CDN global, cómputo multi-AZ y datos replicados | Resiliencia y rendimiento de extremo a extremo. |

## Si cae us-east-1a

El ALB redirige tráfico hacia las tareas sanas de `us-east-1b`, ECS repone capacidad en la zona activa y el NAT local mantiene la salida a los microservicios externos. DynamoDB continúa operando como servicio regional multi-AZ. RDS [promueve automáticamente el standby y actualiza el DNS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html); el backend debe reconectar, re-resolver el endpoint y reintentar operaciones idempotentes con backoff.

## Qué agregaría para producción

- **AWS WAF** en CloudFront para filtrar ataques web y bots en el borde.
- **AWS Secrets Manager** para credenciales de PostgreSQL y API keys externas con rotación.
- **Amazon CloudWatch** para logs centralizados, métricas y alarmas de Auto Scaling.
