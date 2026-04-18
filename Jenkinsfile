# Jenkinsfile
// Jenkinsfile
pipeline {
    agent {
        kubernetes {
            yaml '''
apiVersion: v1
kind: Pod
spec:
  serviceAccountName: jenkins
  containers:
    - name: docker
      image: docker:24-dind
      securityContext:
        privileged: true
      volumeMounts:
        - name: docker-sock
          mountPath: /var/run/docker.sock
    - name: tools
      image: amazon/aws-cli:2.15.0
      command: ["cat"]
      tty: true
  volumes:
    - name: docker-sock
      hostPath:
        path: /var/run/docker.sock
'''
        }
    }

    environment {
        AWS_REGION       = 'ap-south-1'
        ECR_REGISTRY     = credentials('ecr-registry-url')
        IMAGE_TAG        = "${BUILD_NUMBER}-${GIT_COMMIT.take(7)}"
        SONAR_HOST_URL   = 'http://sonarqube.monitoring:9000'
        HELM_RELEASE     = 'shopease'
        K8S_NAMESPACE    = 'shopease'
        SLACK_CHANNEL    = '#devops-alerts'
    }

    options {
        timeout(time: 45, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '10'))
        disableConcurrentBuilds()
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.GIT_AUTHOR = sh(script: 'git log -1 --format="%an"', returnStdout: true).trim()
                    env.COMMIT_MSG = sh(script: 'git log -1 --format="%s"', returnStdout: true).trim()
                }
            }
        }

        stage('SAST — SonarQube') {
            steps {
                withSonarQubeEnv('SonarQube') {
                    withCredentials([string(credentialsId: 'sonar-token', variable: 'SONAR_TOKEN')]) {
                        sh '''
                            sonar-scanner \
                              -Dsonar.projectKey=shopease \
                              -Dsonar.sources=./backend,./frontend/src \
                              -Dsonar.host.url=${SONAR_HOST_URL} \
                              -Dsonar.login=${SONAR_TOKEN} \
                              -Dsonar.qualitygate.wait=true \
                              -Dsonar.python.version=3.11
                        '''
                    }
                }
            }
            post {
                failure {
                    slackSend channel: env.SLACK_CHANNEL,
                              color: 'danger',
                              message: "❌ SAST failed on ${env.BRANCH_NAME} — ${env.COMMIT_MSG}"
                }
            }
        }

        stage('Snyk — Dependency Scan') {
            steps {
                withCredentials([string(credentialsId: 'snyk-token', variable: 'SNYK_TOKEN')]) {
                    sh '''
                        # Scan Python dependencies
                        cd backend
                        snyk auth ${SNYK_TOKEN}
                        snyk test --severity-threshold=high --file=requirements.txt || \
                            echo "WARN: Snyk found vulnerabilities, check report"
                        snyk monitor --project-name=shopease-backend

                        # Scan Node dependencies
                        cd ../frontend
                        snyk test --severity-threshold=high --file=package.json || \
                            echo "WARN: Snyk found vulnerabilities, check report"
                    '''
                }
            }
        }

        stage('Build Docker Images') {
            parallel {
                stage('Build Backend') {
                    steps {
                        container('docker') {
                            sh """
                                docker build \
                                  --no-cache \
                                  --build-arg BUILD_DATE=\$(date -u +'%Y-%m-%dT%H:%M:%SZ') \
                                  --build-arg GIT_COMMIT=${GIT_COMMIT} \
                                  --label "git.commit=${GIT_COMMIT}" \
                                  --label "build.number=${BUILD_NUMBER}" \
                                  -t ${ECR_REGISTRY}/shopease/backend:${IMAGE_TAG} \
                                  -t ${ECR_REGISTRY}/shopease/backend:latest \
                                  ./backend
                            """
                        }
                    }
                }
                stage('Build Frontend') {
                    steps {
                        container('docker') {
                            sh """
                                docker build \
                                  -t ${ECR_REGISTRY}/shopease/frontend:${IMAGE_TAG} \
                                  -t ${ECR_REGISTRY}/shopease/frontend:latest \
                                  ./frontend
                            """
                        }
                    }
                }
            }
        }

        stage('Trivy — Container Scan') {
            parallel {
                stage('Scan Backend') {
                    steps {
                        sh """
                            trivy image \
                              --exit-code 0 \
                              --severity HIGH,CRITICAL \
                              --format template \
                              --template "@/usr/local/share/trivy/templates/junit.tpl" \
                              --output trivy-backend-results.xml \
                              ${ECR_REGISTRY}/shopease/backend:${IMAGE_TAG}

                            # Fail on CRITICAL only
                            trivy image \
                              --exit-code 1 \
                              --severity CRITICAL \
                              --ignore-unfixed \
                              ${ECR_REGISTRY}/shopease/backend:${IMAGE_TAG}
                        """
                    }
                    post {
                        always {
                            junit allowEmptyResults: true, testResults: 'trivy-backend-results.xml'
                        }
                    }
                }
                stage('Scan Frontend') {
                    steps {
                        sh """
                            trivy image \
                              --exit-code 1 \
                              --severity CRITICAL \
                              --ignore-unfixed \
                              ${ECR_REGISTRY}/shopease/frontend:${IMAGE_TAG}
                        """
                    }
                }
            }
        }

        stage('Trivy — IaC & Config Scan') {
            steps {
                sh """
                    # Scan Terraform configs
                    trivy config --exit-code 0 --severity HIGH,CRITICAL ./terraform

                    # Scan Kubernetes manifests
                    trivy config --exit-code 0 --severity HIGH,CRITICAL ./helm

                    # Scan Dockerfiles
                    trivy config --exit-code 0 ./backend/Dockerfile ./frontend/Dockerfile
                """
            }
        }

        stage('Push to ECR') {
            when { branch pattern: "main|develop|release/*", comparator: "GLOB" }
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-credentials']]) {
                    sh """
                        aws ecr get-login-password --region ${AWS_REGION} | \
                          docker login --username AWS --password-stdin ${ECR_REGISTRY}

                        docker push ${ECR_REGISTRY}/shopease/backend:${IMAGE_TAG}
                        docker push ${ECR_REGISTRY}/shopease/backend:latest
                        docker push ${ECR_REGISTRY}/shopease/frontend:${IMAGE_TAG}
                        docker push ${ECR_REGISTRY}/shopease/frontend:latest
                    """
                }
            }
        }

        stage('Deploy to EKS') {
            when { branch 'main' }
            steps {
                withCredentials([
                    [$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-credentials'],
                    [  $class: 'FileBinding', credentialsId: 'kubeconfig', variable: 'KUBECONFIG']
                ]) {
                    sh """
                        aws eks update-kubeconfig --name shopease-eks --region ${AWS_REGION}

                        helm upgrade --install ${HELM_RELEASE} ./helm/shopease \
                          --namespace ${K8S_NAMESPACE} \
                          --create-namespace \
                          --set global.imageRegistry=${ECR_REGISTRY} \
                          --set backend.image.tag=${IMAGE_TAG} \
                          --set frontend.image.tag=${IMAGE_TAG} \
                          --set ingress.host=shopease.yourdomain.com \
                          --atomic \
                          --timeout 5m \
                          --wait

                        kubectl rollout status deployment/shopease-backend -n ${K8S_NAMESPACE}
                        kubectl rollout status deployment/shopease-frontend -n ${K8S_NAMESPACE}
                    """
                }
            }
        }

        stage('Smoke Test') {
            when { branch 'main' }
            steps {
                sh """
                    sleep 20
                    curl -sf https://shopease.yourdomain.com/health || exit 1
                    curl -sf https://shopease.yourdomain.com/api/products || exit 1
                    echo "✅ Smoke tests passed"
                """
            }
        }
    }

    post {
        success {
            slackSend channel: env.SLACK_CHANNEL, color: 'good',
                      message: "✅ Deployed ${env.HELM_RELEASE}:${env.IMAGE_TAG} to production by ${env.GIT_AUTHOR} — ${env.COMMIT_MSG}"
        }
        failure {
            slackSend channel: env.SLACK_CHANNEL, color: 'danger',
                      message: "❌ Pipeline failed for ${env.BRANCH_NAME} — check ${env.BUILD_URL}"
        }
        always {
            cleanWs()
        }
    }
}