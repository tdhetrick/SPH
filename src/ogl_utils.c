/*
The MIT License (MIT)

Copyright (c) 2014 Adam Simpson

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
*/

#include <stdio.h>
#include <assert.h>
#include <sys/stat.h>
#include <stdlib.h>
#include "ogl_utils.h"


void show_program_log(GLuint program)
{
    char log[1024];
    glGetProgramInfoLog(program, sizeof(log), NULL, log);
    printf("%d:program:\n%s\n", program, log);

}

void showlog(GLint shader)
{
   // Prints the compile log for a shader
   char log[1024];
   glGetShaderInfoLog(shader,sizeof(log), NULL, log);
   printf("%d:shader:\n%s\n", shader, log);
}

void compile_shader(GLuint shader, const char *file_name)
{
    //int rank;
    // Read shader source from file_name
    FILE *fh = fopen(file_name, "r");
    //MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    //fprintf(stderr, "Looking for shader %s on node %d\n", file_name, rank);
    if(!fh) {
        printf("Error: Failed to open shader\n");
        return;
    }
    struct stat statbuf;
    if (stat(file_name, &statbuf) != 0) {
        printf("Error: Failed to stat shader\n");
        fclose(fh);
        return;
    }
    char *shader_source = (char *) malloc(statbuf.st_size + 1);
    if (!shader_source) {
        printf("Error: Failed to allocate shader source buffer\n");
        fclose(fh);
        return;
    }
    size_t bytes_read = fread(shader_source, 1, statbuf.st_size, fh);
    if (bytes_read != (size_t) statbuf.st_size) {
        printf("Error: Failed to read shader source\n");
        free(shader_source);
        fclose(fh);
        return;
    }
    shader_source[statbuf.st_size] = '\0';
    fclose(fh);

    // Compile shader
    const GLchar *gl_shader_source = shader_source;
    glShaderSource(shader, 1, &gl_shader_source, NULL);
    glCompileShader(shader);

    showlog(shader);

    free(shader_source);
}
