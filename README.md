Baixe o AWS CLI na sua maquina
Crie um usuario com a politica "AdministratorAccess" no IAM
Crie uma chave de acesso para o usuario 
Usando o comando "aws configure" configure as variaveis Acesskey, SecretAcessKey e RegionName do AWS CLI

Baixe o terraform
Entre na pasta "infra" e inicialize o terraform com "terraform init"
Aplique o plano de execução com "terraform apply tfplan"

Depois de finalizada a aplicação da infra é preciso criar a tabela no DB RDS
Voce pode se conectar diretamente ao banco utilizando um cliente postgress no seu pc ou utilizar a maquina master
Conecte-se ao banco com as variaveis que estão no arquivo main.tf, e o host voce pode encontrar na descrição do DB na AWS
