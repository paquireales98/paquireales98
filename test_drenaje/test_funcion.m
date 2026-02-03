% Parámetros conocidos
x0 = 40;      % Ejemplo: posición x conocida
y0 = 1;      % Ejemplo: valor y conocido
ADT = 30;      % Valor de x donde se busca y cercano a cero
epsilon = 0.01; % Valor pequeño deseado en x1

% Buscamos b numéricamente
f = @(b) (y0/(exp(b*ADT)-1))*(exp(b*x0)-1) - epsilon; % Función objetivo
b = fzero(f, -1); % Usar un valor inicial negativo

% Calculamos 'a'
a = y0/(exp(b*ADT)-1);

% Graficamos
x = linspace(0, ADT, 100);
y = a*(exp(b*x)-1);

figure
plot(x, y, 'LineWidth', 2)
hold on
plot([0 x0 ADT], [0 a*(exp(b*x0)-1) y0], 'ro', 'MarkerFaceColor','r')
grid on
xlabel('x')
ylabel('y')
title('Función Exponencial ajustada')
legend('y(x)', '(0,0)','(x_1, y(x_1))','(x_0, y_0)')