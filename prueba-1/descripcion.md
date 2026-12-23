# Aplicación web en AWS

[Ver el diagrama](diagrama.png) · [Consultar costos](costos.md)

La aplicación separa la entrega del frontend de la ejecución de la API. Cuando un usuario abre la aplicación, puede descargar el código JavaScript desde un punto de presencia cercano sin ocupar capacidad del backend. La API y sus datos se distribuyen entre dos zonas de disponibilidad (AZ) de una misma región.

Elegí **`us-east-1` (N. Virginia)** por costo. CloudFront tiene [puntos de presencia en Buenos Aires y São Paulo](https://aws.amazon.com/cloudfront/features/), pero cada consulta dinámica debe llegar al origen. Para usuarios del Cono Sur, mediría la latencia de la API antes de considerar **`sa-east-1` (São Paulo)**. El análisis de costos simula un aumento del 35–45 % sobre el total. Para decidir, cotizaría cada servicio en ambas regiones y revisaría los requisitos de residencia de datos.

## Del navegador al backend

Route 53 resuelve el dominio mediante un registro alias a CloudFront. El navegador se conecta directamente a la distribución por HTTPS. AWS Certificate Manager (ACM) administra los certificados TLS. CloudFront elige el origen según la ruta de la solicitud.

- **`/*`** sirve la aplicación de página única (SPA) en JavaScript. Si un archivo falta en la caché, CloudFront firma la solicitud a Amazon S3 mediante Origin Access Control (OAC). La política del bucket privado solo permite que esa distribución lea los objetos.
- **`/api/*`** tiene prioridad y desactiva la caché para evitar compartir respuestas personalizadas. CloudFront envía las solicitudes por HTTPS a través del Internet Gateway (IGW) al Application Load Balancer (ALB). Una lista de prefijos de CloudFront y una cabecera secreta de origen [restringen el acceso al ALB](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/restrict-access-to-load-balancer.html).

La VPC `10.0.0.0/16` separa el tráfico en tres capas por zona.

| Subred | `us-east-1a` | `us-east-1b` |
| --- | --- | --- |
| Pública | `10.0.1.0/24` | `10.0.2.0/24` |
| Aplicación privada | `10.0.11.0/24` | `10.0.12.0/24` |
| Datos privados | `10.0.21.0/24` | `10.0.22.0/24` |

Un único ALB público tiene un nodo en cada zona, comprueba la salud de las tareas y distribuye las solicitudes entre las disponibles. Amazon ECS ejecuta el backend sin estado en AWS Fargate. Las tareas carecen de IP pública y solo aceptan tráfico del ALB. Auto Scaling ajusta la cantidad de tareas según el uso de CPU. Con ambas zonas disponibles, el diseño prevé un mínimo de dos tareas distribuidas a razón de una por zona.

## Datos y servicios externos

Para las transacciones, las tareas de ambas zonas se conectan al mismo endpoint DNS de RDS PostgreSQL Multi-AZ por el puerto 5432. Inicialmente apunta al primario `db.t4g.medium` en `us-east-1a`. RDS replica los cambios de forma sincrónica al standby de `us-east-1b`, reservado para la recuperación.

DynamoDB On-Demand permite consultar datos por clave, como sesiones, sin aprovisionar capacidad. Las tablas de rutas de ambas subredes de aplicación dirigen ese tráfico al VPC Gateway Endpoint de DynamoDB. Así, las solicitudes permanecen dentro de AWS y evitan los cargos de procesamiento por NAT.

Cada tarea puede consumir los dos microservicios externos por HTTPS. Hay dos NAT Gateways públicos, uno por zona. La ruta predeterminada de cada subred de aplicación usa el NAT de su propia zona y luego el IGW.

## Si cae us-east-1a

El ALB deriva tráfico a las tareas sanas de `us-east-1b`. ECS intenta recuperar allí la capacidad deseada y el NAT local conserva la salida a Internet. DynamoDB sigue disponible como servicio regional multi-AZ. RDS [promueve el standby y actualiza el DNS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html). Durante la transición pueden fallar operaciones en curso. El backend debe renovar las conexiones, resolver nuevamente el endpoint y reintentar con espera progresiva las operaciones seguras.

## Qué agregaría para producción

- **AWS WAF** en CloudFront para filtrar solicitudes maliciosas.
- **AWS Secrets Manager** para guardar las credenciales de PostgreSQL y las API keys de los microservicios.
- **Amazon CloudWatch** para centralizar la observabilidad y configurar alarmas de Auto Scaling.
