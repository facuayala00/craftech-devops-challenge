# Aplicación web en AWS

[Ver el diagrama](diagrama.png) · [Ver estimación de costos](costos.md)

## Introducción

Esta arquitectura plantea una aplicación web escalable y de alta disponibilidad en **AWS** (`us-east-1`, en dos zonas: `us-east-1a` y `us-east-1b`). Separa el frontend estático del backend para soportar cargas variables, alta disponibilidad, base relacional y NoSQL, y el consumo de 2 microservicios externos con servicios distribuidos.

## Descripción del diagrama

El tráfico entra por **Route 53** (DNS), que apunta a **Amazon CloudFront** con HTTPS (**ACM**). CloudFront separa el tráfico por ruta:

- **`/*` (Frontend JS):** sirve el sitio estático desde un bucket privado de **Amazon S3** usando **OAC** (*Origin Access Control*), así nadie entra directo al bucket sin pasar por CloudFront.
- **`/api/*` (Backend):** manda las requests sin caché al **Application Load Balancer (ALB)** pasando por el **Internet Gateway (IGW)**.

Dentro de la **VPC (`10.0.0.0/16`)** dividí la red en 3 capas por zona:

- **Subnets públicas (`10.0.1.0/24` y `10.0.2.0/24`):** tienen el **ALB** y 2 **NAT Gateways** (uno por zona).
- **Subnets privadas de aplicación (`10.0.11.0/24` y `10.0.12.0/24`):** corren el backend en **Amazon ECS con AWS Fargate** (mínimo 1 tarea por zona, con Auto Scaling). El ALB termina HTTPS y reenvía al backend en `HTTP :8000`.
- **Subnets privadas de datos (`10.0.21.0/24` y `10.0.22.0/24`):** tienen **Amazon RDS PostgreSQL Multi-AZ** (`db.t4g.medium`). Ambas zonas usan el mismo endpoint DNS en el puerto `5432` apuntando al primario (`us-east-1a`), con replicación sincrónica hacia el standby (`us-east-1b`).

Para datos no relacionales el backend usa **Amazon DynamoDB On-Demand** a través de un **VPC Gateway Endpoint** (así el tráfico queda dentro de AWS y no paga NAT). Para consumir los **2 microservicios externos** por HTTPS, las tareas salen por el **NAT Gateway** de su zona hacia el IGW.

## Decisiones de diseño

- **Región `us-east-1` vs. `sa-east-1`:** elegí N. Virginia porque es bastante más barata que São Paulo (~35–45 % menos) y CloudFront ya acerca el frontend desde nodos en Buenos Aires y São Paulo. Solo movería el backend a São Paulo por latencia de API o requisitos legales de residencia de datos.
- **ECS Fargate sobre EC2 o EKS:** no requiere mantener servidores ni parches como EC2, evita la complejidad de administrar un Kubernetes completo para una sola app, y escala por tarea según la carga.
- **RDS PostgreSQL Multi-AZ y DynamoDB On-Demand:** RDS resuelve backups, parches y failover automático sin mantener Postgres a mano en EC2; DynamoDB escala solo y ya es multi-AZ.
- **2 NAT Gateways (1 por zona):** si pongo uno solo y esa zona se cae, las tareas de la otra zona pierden salida hacia los 2 microservicios externos.
- **Si cae `us-east-1a`:** el ALB desvía el tráfico a `us-east-1b`, ECS levanta tareas nuevas ahí, el NAT local mantiene la salida externa, DynamoDB sigue andando normal y RDS promueve el standby a primario actualizando su DNS.

## Cobertura de requisitos

| Requisito | Solución |
| --- | --- |
| Cargas variables | Auto Scaling en ECS Fargate, DynamoDB On-Demand y CloudFront |
| Alta disponibilidad (HA) | 2 AZ, ALB multi-AZ, 2 NAT Gateways y RDS Multi-AZ |
| Frontend en JS | Bundle estático en S3 privado (OAC) distribuido con CloudFront |
| DB relacional y NoSQL | RDS PostgreSQL Multi-AZ y Amazon DynamoDB |
| 2 microservicios externos | Salida HTTPS desde subnets privadas vía NAT Gateway → IGW |
| Soluciones distribuidas | CDN global, contenedores en 2 zonas y bases replicadas |

## Aspectos a mejorar

Para no recargar el diagrama base dejé afuera 3 servicios que sumaría en prod: **AWS WAF** en CloudFront para filtrar tráfico malicioso, **AWS Secrets Manager** para guardar contraseñas y API keys, y **Amazon CloudWatch** para logs, métricas y alarmas centralizadas.
